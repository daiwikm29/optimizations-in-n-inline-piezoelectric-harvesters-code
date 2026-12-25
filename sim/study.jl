# AI-written (Claude Code, 2026-12-24); reviewed by D.M. on YYYY-MM-DD
# The manager: finds the best layout for n harvesters by calling run_sweep.jl and reading its results.
# Built one part at a time. DONE: reading finished results, and the preview.
# NOT BUILT YET: starting the runs, D.M.'s rules for a winner, and the report.
#
# From the repo root:
#   julia +1.11.9 --project=sim -e 'include("sim/study.jl"); study(3; preview=true)'
# The preview only reads files. It never starts a simulation or creates a folder.
include("optimizer.jl")   # for all_layouts

const RUNS = normpath(joinpath(@__DIR__, "..", "runs"))

# ---------- reading finished results ----------

# the folder run_sweep.jl uses for these settings (the names must match the ones it makes)
function sweep_folder(n, ustar; grid=16, dt=1.0, tank=16, tmax=600, runs_dir=RUNS)
    suffix = (grid == 16 ? "" : "_D$grid") * (dt == 1 ? "" : "_dt$(float(dt))") *
             (tank == 16 ? "" : "_height$(tank)D") * (tmax == 600 ? "" : "_tmax$tmax")
    return joinpath(runs_dir, "rise_sweep_n$(n)_U$(float(ustar))$suffix")
end

numbers(text) = parse.(Float64, split(text))

# one line of summary.csv, or nothing if it is cut off (a sweep may be writing it right now)
function read_row(line, n)
    parts = split(line, ',')
    length(parts) == 8 || return nothing
    try
        row = (; gaps = numbers(parts[1]), total = parse(Float64, parts[2]), steady = parse(Bool, parts[3]),
                 seconds = parse(Float64, parts[4]), power = numbers(parts[6]),
                 amplitude = numbers(parts[7]), frequency = numbers(parts[8]))
        complete = length(row.gaps) == n - 1 && length(row.power) == length(row.amplitude) == length(row.frequency) == n
        return complete ? row : nothing
    catch
        return nothing
    end
end

"""
    read_sweep(n, ustar; grid, dt, tank, tmax)

Every finished layout in that sweep, as a Dict: gaps => (; gaps, total, steady, seconds, power,
amplitude, frequency). Unsteady layouts are included, so always check `steady` before ranking.
"""
function read_sweep(n, ustar; settings...)
    file = joinpath(sweep_folder(n, ustar; settings...), "summary.csv")
    results = Dict{Vector{Float64},NamedTuple}()
    isfile(file) || return results
    skipped = 0
    for line in Iterators.drop(eachline(file), 1)
        row = read_row(line, n)
        row === nothing ? (skipped += 1) : (results[row.gaps] = row)
    end
    skipped > 0 && @warn "$skipped unreadable line(s) skipped in $file"
    return results
end

# ---------- the plan and its time ----------

# Speeds measured on D.M.'s Mac on 2026-12-24 with 10 runs at once. Estimates only, never results.
const STEP_COST = Dict(2 => 1.61, 3 => 2.03, 4 => 2.34, 5 => 2.79, 6 => 3.82, 7 => 5.59, 8 => 7.64)
const FAST, SLOW = 350, 600                     # a quick run settles near t = 350, a slow one stops at 600
const GRID_COST, TANK_COST, STEP_HALF_COST = 10, 2, 2          # times a normal run
const SMALL_MOVES = Dict(2 => 10, 3 => 40, 4 => 85, 5 => 145, 6 => 195, 7 => 260, 8 => 360)   # from tests on made-up problems

# hours for some layouts, if every run lasts until time t. Ten runs at once finish about as fast as
# 3.5 running alone would, so a batch smaller than that can't be faster than one run by itself
function hours(n, layouts, t)
    columns(g) = 64ceil(Int, (24 + sum(g))/4)   # tank length in grid cells, as in row_positions
    small_batch = isempty(layouts) ? 1 : max(1, 3.5/length(layouts))
    return small_batch * sum(g -> STEP_COST[n]/STEP_COST[3] * 0.230e-3 * columns(g) * t, layouts; init=0.0)/3600
end

"The stages study will go through, with the new runs and hours for each. Reads files only."
function make_plan(n, ustar; gap_max=12.0, max_runs=500, runs_dir=RUNS)
    done = read_sweep(n, ustar; runs_dir)
    new(layouts) = [g for g in layouts if !haskey(done, g)]
    even = [fill(g, n - 1) for g in 1.5:0.5:gap_max]
    typical = fill((1.5 + gap_max)/2, n - 1)    # a middle-sized layout, for runs we can't name yet
    stages = NamedTuple[]
    # exact=false means the number of runs is a guess, because it depends on the results
    function stage!(name, layouts, exact; cost=1, fast=FAST, slow=SLOW)
        push!(stages, (; name, runs = length(layouts), exact, fast = cost*hours(n, layouts, fast), slow = cost*hours(n, layouts, slow)))
    end

    step = n == 2 ? 0.25 : 0.5
    choices = length(1.5:step:gap_max)
    n_left = big(choices)^(n - 1) - count(g -> all(x -> isinteger((x - 1.5)/step) && x <= gap_max, g), keys(done))
    method = n_left <= max_runs ? "map" : "optimizer"

    if n > 2
        stage!("even layouts", new(even), true)
    end
    if method == "map"
        stage!("map of every layout", setdiff(new(all_layouts(n - 1, 1.5:step:gap_max)), n > 2 ? even : []), true)
        n > 2 && stage!("0.25D steps around the best few", fill(typical, 24), false)
    else
        # the same first grids as run_sweep.jl
        first = n <= 3 ? all_layouts(n - 1, 1.5:1.0:gap_max) : n == 4 ? all_layouts(3, 1.5:2.0:gap_max) :
                n == 5 ? all_layouts(4, 2.0:3.0:gap_max) : Vector{Float64}[]
        if n <= 5
            stage!("optimizer: first grid", setdiff(new(first), n > 2 ? even : []), true)
        else
            stage!("optimizer: best shorter rows plus one gap", fill(typical, 66), false)
        end
        others = count(g -> !(g in first) && !(g in even), keys(done))      # small moves already finished
        stage!("optimizer: small moves", fill(typical, max(0, SMALL_MOVES[n] - others)), false)
    end
    unsteady = count(r -> !r.steady, values(done))
    stage!("longer reruns of unsteady layouts", fill(typical, 10), false; fast=1200, slow=1200)
    n > 2 && stage!("even layout as long as the winner", [typical], false)
    n_check = n > 2 ? 5 : 2
    stage!("recheck: finer grid", fill(typical, n_check), false; cost=GRID_COST)
    stage!("recheck: 32D tank", fill(typical, n_check), false; cost=TANK_COST)
    stage!("recheck: half step", [typical], false; cost=STEP_HALF_COST)
    return (; method, n_left, n_done = length(done), unsteady, stages)
end

function print_plan(n, ustar, plan; error_size, max_runs)
    println("\nPLAN for ", n, " harvesters at U* = ", ustar, "   (nothing has been started)")
    println("Finished so far: ", plan.n_done, " layouts, ", plan.unsteady, " of them not steady")
    println("Layouts left in a full map: ", plan.n_left, ", so study will use the ", plan.method, " (the limit is ", max_runs, ")\n")
    show_hours(h) = 0 < h < 0.05 ? "<0.1" : string(round(h, digits=1))
    println(rpad("Stage", 44), lpad("New runs", 10), "   Hours, 10 runs at once")
    for s in plan.stages
        println(rpad(s.name, 44), lpad((s.exact ? "" : "~") * string(s.runs), 10), "   ",
                s.fast == s.slow ? "about " * show_hours(s.fast) : show_hours(s.fast) * " to " * show_hours(s.slow))
    end
    total(f) = round(sum(f, plan.stages), digits=1)
    println(rpad("Total", 44), lpad("~" * string(sum(s -> s.runs, plan.stages)), 10), "   ", total(s -> s.fast), " to ", total(s -> s.slow))
    println("\n~ is a guess, because the number of runs depends on the results.")
    error_size === nothing && println("No error_size given: study will not give a verdict without it.")
    n >= 6 && println("Rows of 6 or more build on the ", n - 1, "-harvester results, so finish those first.")
end

"""
    study(n; ustar=4.752, gap_max=12.0, error_size=nothing, max_runs=500, preview=false)

Find the best layout for n harvesters. `gap_max` limits each gap, not the whole row. `error_size`
is a percent of the best total. Only `preview=true` works so far.
"""
function study(n; ustar=4.752, gap_min=1.5, gap_max=12.0, error_size=nothing, max_runs=500, preview=false, runs_dir=RUNS)
    n in 2:8 || error("n must be from 2 to 8")
    gap_min == 1.5 || error("only gap_min=1.5 works for now, because run_sweep.jl always starts at 1.5")
    gap_max > gap_min || error("gap_max must be bigger than gap_min")
    error_size === nothing || error_size > 0 || error("error_size is a percent and must be above 0")
    preview || error("study can't start runs yet. Use preview=true")
    plan = make_plan(n, ustar; gap_max, max_runs, runs_dir)
    print_plan(n, ustar, plan; error_size, max_runs)
    return plan
end
# end AI-written
