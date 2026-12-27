# AI-written (Claude Code, 2026-12-24); reviewed by D.M. on YYYY-MM-DD
# The manager: finds the best layout for n harvesters by calling run_sweep.jl and reading its results.
#
# From the repo root:
#   julia +1.11.9 --project=sim -e 'include("sim/study.jl"); study(3; preview=true)'     show the plan only
#   julia +1.11.9 --project=sim -e 'include("sim/study.jl"); study(3)'                    everything for 3 harvesters
# study(3) also measures the error size and saves it. The other rows read it, so run study(3) first.
# The preview only reads files. It never starts a simulation or creates a folder.
# If study stops, start it again with the same command. Every finished run is reused.
#
# What decides a winner is in study_rules.jl, written by D.M. This file only makes run lists, starts
# run_sweep.jl, reads what it saved, and writes the report.
using Dates
include("optimizer.jl")   # for all_layouts
include("row.jl")         # for D.M.'s window_powers and Harvester
include(get(ENV, "RULES_FILE", "study_rules.jl"))

const RUNS = normpath(joinpath(@__DIR__, "..", "final_runs"))

# ---------- D.M.'s settings (Claude Code, 2026-12-25) ----------
# nothing means not decided yet. study stops before starting any run that needs a missing one.
const MAIN_TANK  = 56          # D.M., 2026-12-25: tank height for every main run, in diameters
# AI-written (Codex, 2026-12-25); reviewed by D.M. on YYYY-MM-DD
const CHECK_TANK = 112         # the taller tank for the tank test and the tank rechecks, in diameters
const REGIONS    = 8           # optimizer: how many of the best regions to refine
# end AI-written
const MOVE_LIMIT =  0.05    # optimizer: move to a neighbor only if it gains more than this percent. Never decides a winner
# Runs, error sizes and reports for each tank height are kept apart, in folders ending in _height56D
# and so on. Only 16D has no ending.
height_ending(tank) = tank == 16 ? "" : "_height$(tank)D"
study_folder(runs_dir, n, ustar, tank) = joinpath(runs_dir, "study_n$(n)_U$(ustar)$(height_ending(tank))")

# ---------- reading finished results ----------

# the folder run_sweep.jl uses for these settings (the names must match the ones it makes)
function sweep_folder(n, ustar; grid=16, dt=1.0, tank=16, tmax=600, runs_dir=RUNS)
    suffix = (grid == 16 ? "" : "_D$grid") * (dt == 1 ? "" : "_dt$(float(dt))") *
             height_ending(tank) * (tmax == 600 ? "" : "_tmax$tmax")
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
const GRID_COST, STEP_HALF_COST = 10, 2       # times a normal run. A taller tank costs about its height
const SMALL_MOVES = Dict(2 => 10, 3 => 40, 4 => 85, 5 => 145, 6 => 195, 7 => 260, 8 => 360)   # with 3 regions, from tests on made-up problems

# hours for some layouts, if every run lasts until time t. Ten runs at once finish about as fast as
# 3.5 running alone would, so a batch smaller than that can't be faster than one run by itself
function hours(n, layouts, t)
    columns(g) = 64ceil(Int, (24 + sum(g))/4)   # tank length in grid cells, as in row_positions
    small_batch = isempty(layouts) ? 1 : max(1, 3.5/length(layouts))
    return small_batch * sum(g -> STEP_COST[n]/STEP_COST[3] * 0.230e-3 * columns(g) * t, layouts; init=0.0)/3600
end

"The stages study will go through, with the new runs and hours for each. Reads files only."
function make_plan(n, ustar; gap_max=12.0, max_runs=500, error_size=nothing, runs_dir=RUNS,
                   tank=MAIN_TANK, check_tank=CHECK_TANK, regions=REGIONS)
    done = read_sweep(n, ustar; tank, runs_dir)
    tank_cost = something(check_tank, 2tank)/tank        # guess double the height if it is not decided
    new(layouts) = [g for g in layouts if !haskey(done, g)]
    even = [fill(g, n - 1) for g in 1.5:0.5:gap_max]
    typical = fill((1.5 + gap_max)/2, n - 1)    # a middle-sized layout, for runs we can't name yet
    stages = NamedTuple[]
    # exact=false means the number of runs is a guess, because it depends on the results
    function stage!(name, layouts, exact; cost=1, fast=FAST, slow=SLOW)
        push!(stages, (; name, runs = length(layouts), exact, fast = cost*tank/16*hours(n, layouts, fast), slow = cost*tank/16*hours(n, layouts, slow)))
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
        on_1D_map(g) = n == 4 && all(x -> isinteger(x - 1.5), g)
        others = count(g -> !(g in first) && !(g in even) && !on_1D_map(g), keys(done))      # small moves already finished
        moves = round(Int, SMALL_MOVES[n] * something(regions, 3)/3)
        stage!("optimizer: small moves", fill(typical, max(0, moves - others)), false)
    end
    if n == 3 && error_size === nothing
        # AI-written (Codex, 2026-12-26); reviewed by D.M. on YYYY-MM-DD
        if ustar == MAIN_USTAR
            longer = read_sweep(n, ustar; tank, runs_dir, tmax=LONG)
            pending = pending_long_gaps(done, longer, gap_max)
            isempty(pending) || stage!("long gaps before error checks", pending, false; fast=LONG, slow=LONG)
        end
        # end AI-written
        stage!("measure the error size (3 layouts, 3 tests)", fill(typical, 3), false; cost=GRID_COST + tank_cost + STEP_HALF_COST)
        push!(stages, (; pop!(stages)..., runs=9))
    end
    unsteady = count(r -> !r.steady, values(done))
    stage!("longer reruns of unsteady layouts", fill(typical, 10), false; fast=1200, slow=1200)
    n > 2 && stage!("even layout as long as the winner", [typical], false)
    n_check = n > 2 ? 5 : 2
    stage!("recheck: finer grid", fill(typical, n_check), false; cost=GRID_COST)
    stage!("recheck: taller tank", fill(typical, n_check), false; cost=tank_cost)
    stage!("recheck: half step", [typical], false; cost=STEP_HALF_COST)
    return (; method, n_left, n_done = length(done), unsteady, stages)
end

function print_plan(n, ustar, plan; error_size, max_runs, tank, check_tank, move_limit, regions)
    println("\nPLAN for ", n, " harvesters at U* = ", ustar, "   (nothing has been started)")
    show_setting(x, unit) = x === nothing ? "NOT SET" : "$x$unit"
    println("Main tank: ", tank, "D   taller tank for checks: ", show_setting(check_tank, "D"),
            "   move limit: ", show_setting(move_limit, "%"), "   regions: ", show_setting(regions, ""))
    println("Finished so far: ", plan.n_done, " layouts, ", plan.unsteady, " of them not steady")
    println("Layouts left in a full map: ", plan.n_left, ", so study will use the ", plan.method, " (the limit is ", max_runs, ")\n")
    show_hours(h) = 0 < h < 0.05 ? "<0.1" : string(round(h, digits=1))
    println(rpad("Stage", 44), lpad("New runs", 10), "   Hours, 10 runs at once on the Mac")
    for s in plan.stages
        println(rpad(s.name, 44), lpad((s.exact ? "" : "~") * string(s.runs), 10), "   ",
                s.fast == s.slow ? "about " * show_hours(s.fast) : show_hours(s.fast) * " to " * show_hours(s.slow))
    end
    total(f) = round(sum(f, plan.stages), digits=1)
    println(rpad("Total", 44), lpad("~" * string(sum(s -> s.runs, plan.stages)), 10), "   ", total(s -> s.fast), " to ", total(s -> s.slow))
    println("\n~ is a guess, because the number of runs depends on the results.")
    error_size === nothing && println(n == 3 ? "The error size will be measured on the way." : "There is no error size yet, so run study(3) first.")
    error_size === nothing || println("Error size: ", round(error_size, sigdigits=4), "%")
    n >= 6 && println("Rows of 6 or more build on the ", n - 1, "-harvester results, so finish those first.")
end

# ---------- what is known so far ----------

const MAIN_USTAR = 4.752        # D.M.: main results use this U*. Others are never rerun, and get no verdict
const RERUN_ALL_LIMIT = 10      # D.M.: with this many unsteady layouts or fewer, rerun them all
const RECHECK_LIMIT = 5         # D.M.: the most layouts to recheck
const LONG = 1200               # D.M.: how long the reruns may last
const FEW = 3                   # how many of the best layouts get 0.25D steps around them

is_even(gaps) = allequal(gaps)
label(gaps) = join(gaps, " ")
strongest_first(rows) = sort(collect(rows); by = r -> (-r.total, r.gaps))   # equal totals go by gaps, so a restart picks the same one
highest(rows) = isempty(rows) ? nothing : first(strongest_first(rows))
missing_rules() = [name for (name, answer) in (
    ("cutoff", cutoff(1.0, 5.0)), ("row_totals", row_totals([[1.0, 1, 1, 1], [1.0, 1, 1, 1]])),
    ("might_win", might_win([1.0, 1, 1, 1], 0.5)), ("still_rising", still_rising([1.0, 1, 1, 1])),
    ("layout_error", layout_error(1.0, 1.0, 1.0, 1.0, 1.0)),
    ("verdict", verdict((normal=1.0, fine=1.0, tall=1.0), (normal=1.0, fine=1.0, tall=1.0), 1.0, 5.0))) if answer === nothing]

# The last windows (at most 4) of an unsteady run, as row totals, from its saved files
const WINDOWS_READ = Dict{String,Any}()
function last_totals(s, gaps; tmax)
    layouts = joinpath(sweep_folder(s.n, s.ustar; tmax, tank=s.tank, runs_dir=s.runs_dir), "layouts")
    found = isdir(layouts) ? filter(f -> contains(f, "_row-" * join(gaps, "-") * "_M"), readdir(layouts)) : String[]
    isempty(found) && error("no saved files for gaps $(label(gaps)) in $layouts")
    folder = joinpath(layouts, last(found))
    windows = get!(WINDOWS_READ, folder) do
        kept = readdlm(joinpath(folder, "settings.csv"), ',')
        value(name) = Float64(only(kept[kept[:, 1] .== name, 2]))
        h = Harvester(; M=value("M"), C=value("C"), K=value("K"), Θ=value("theta"), Cp=value("Cp"), R=value("R"))
        each = map(1:s.n) do i
            d = readdlm(joinpath(folder, "harvester_$i.csv"), ',', Float64; skipstart=1)
            window_powers(h, d[:, 1], d[:, 3], d[:, 5], value("t_min"))
        end
        keep = min(4, minimum(length, each))
        [p[end-keep+1:end] for p in each]
    end
    return row_totals(windows)
end

# Everything the files say right now. Called again after every batch of runs.
function look(s)
    inside(d) = filter(p -> all(<=(s.gap_max), p.first), d)
    read(; settings...) = inside(read_sweep(s.n, s.ustar; runs_dir=s.runs_dir, tank=s.tank, settings...))   # a tank in settings wins
    normal, long = read(), read(; tmax=LONG)
    # a steady normal run is used as it is. An unsteady one is replaced by its longer rerun, if there is one
    layouts = Dict(g => haskey(long, g) && !r.steady ? (; long[g]..., tmax=LONG) : (; r..., tmax=600) for (g, r) in normal)
    steady = [r for r in values(layouts) if r.steady]
    even = highest(filter(r -> is_even(r.gaps), steady))
    irregular = highest(filter(r -> !is_even(r.gaps), steady))
    best = highest(steady)
    # rounded to 4 places for the file name. Row.jl then puts each harvester on the nearest grid cell
    same_length = irregular === nothing ? nothing : fill(round(sum(irregular.gaps)/(s.n - 1), digits=4), s.n - 1)
    # rechecks, each with the same time limit as the layout's normal result, then up to t = 1200 if unsteady
    setups = (fine = (; grid=s.fine_grid), tall = (; tank=s.check_tank), half = (; dt=0.5))
    rechecks = Dict((kind, tmax) => read(; setups[kind]..., tmax) for kind in keys(setups) for tmax in (600, LONG))
    # total power in a recheck, or nothing if it is missing or still unsteady at t = 1200
    function recheck(kind, r)
        for tmax in unique((r.tmax, LONG))
            found = get(rechecks[(kind, tmax)], r.gaps, nothing)
            found !== nothing && found.steady && return found.total
        end
        return nothing
    end
    # the error size for this n: never smaller than the one D.M. gave
    error_here, own_error = s.error_size, nothing
    if s.error_size !== nothing && best !== nothing && isempty(missing_rules())
        changed = [recheck(kind, best) for kind in (:half, :fine, :tall)]
        if !any(isnothing, changed)
            own_error = layout_error(best.total, changed..., best.total)
            error_here = max(s.error_size, own_error)
        end
    end
    n_unsteady = count(r -> !r.steady, values(normal))
    return (; normal, long, layouts, steady, best, even, irregular, same_length, setups, rechecks, recheck, error_here, own_error, n_unsteady)
end

# Why an unsteady layout still matters, using D.M.'s rules. Empty if it doesn't.
function reasons(s, now, gaps; tmax)
    totals = last_totals(s, gaps; tmax)
    why = String[]
    if now.best !== nothing && might_win(totals, cutoff(now.best.total, now.error_here))
        push!(why, "might be the best overall")
    end
    if s.n > 2 && is_even(gaps) && now.even !== nothing && might_win(totals, cutoff(now.even.total, now.error_here))
        push!(why, "might be the best even layout")
    end
    isempty(now.steady) && push!(why, "nothing steady to compare it with")
    gaps == now.same_length && push!(why, "is the even layout with the winner's total length")
    still_rising(totals) && push!(why, "still had rising power")
    return why
end

# The layouts to recheck, and any others within the error size that didn't fit
function recheck_list(s, now)
    same = now.same_length === nothing ? nothing : get(now.layouts, now.same_length, nothing)   # nothing if it crashed
    always = unique(r -> r.gaps, [r for r in (now.irregular, now.even, same) if r !== nothing && r.steady])
    close = filter(r -> r.total >= cutoff(now.best.total, now.error_here), now.steady)
    others = strongest_first(filter(r -> !(r.gaps in [a.gaps for a in always]), close))
    room = max(0, RECHECK_LIMIT - length(always))
    return (; chosen = [always; first(others, room)], left_out = collect(Iterators.drop(others, room)), close)
end

# ---------- measuring the error size ----------
# D.M.'s rule: three different steady 3-harvester layouts, each run with the half step, the finer grid
# and the taller tank. layout_error turns each one into a percent, and the largest is the error size.
#   best:  the highest total
#   close: the highest total with a 1.5D gap, not counting the best
#   long:  the highest total with every gap at least 10D
# If a test is unsteady, it is rerun up to t = 1200. If that is unsteady too, the next layout that fits
# is used instead. If none is left, or it is the best layout, study stops and says so.

const LONG_GAP = 10.0
# AI-written (Codex, 2026-12-26); reviewed by D.M. on YYYY-MM-DD
# When the original map has no steady long case, finish its long-gap reruns
# before measuring error. A saved rerun counts as attempted even if unsteady.
function pending_long_gaps(normal, longer, gap_max)
    gaps = all_layouts(2, LONG_GAP:0.5:gap_max)
    any(g -> haskey(normal, g) && normal[g].steady, gaps) && return Vector{Float64}[]
    return [g for g in gaps if haskey(normal, g) && !haskey(longer, g)]
end
# end AI-written
error_file(runs_dir, tank) = joinpath(study_folder(runs_dir, 3, MAIN_USTAR, tank), "error_size.csv")   # one for each main tank height

# the error size measured at this tank height, or nothing if it has not been measured
function read_error(runs_dir, fine_grid, tank, check_tank)
    file = error_file(runs_dir, tank)
    isfile(file) || return nothing
    kept = Dict(split(line, ',')[1] => last(split(line, ',')) for line in eachline(file))
    parse(Int, kept["fine_grid"]) == fine_grid || error("the saved error size used a grid of $(kept["fine_grid"]), not $fine_grid")
    used = parse(Int, get(kept, "check_tank", "32"))       # the first file, for 16D, was saved before this line existed
    check_tank === nothing || used == check_tank || error("the saved error size used a $(used)D tank for its tank test, not $(check_tank)D")
    return parse(Float64, kept["error_size"])
end

# the settings for one test, first with the layout's own time limit, then with the longer one
test_options(now, kind, r) = [tmax == 600 ? now.setups[kind] : (; now.setups[kind]..., tmax) for tmax in unique((r.tmax, LONG))]

# total power in one test (:steady), the settings still to run (:run), or :failed
function look_at_test(now, kind, r, tried)
    for options in test_options(now, kind, r)
        found = get(now.rechecks[(kind, get(options, :tmax, 600))], r.gaps, nothing)
        if found === nothing
            return (options, r.gaps) in tried ? (:failed, nothing) : (:run, options)
        end
        found.steady && return (:steady, found.total)
    end
    return (:failed, nothing)
end

# Picks the three layouts. Gives back the runs still needed, a reason to stop, or the finished tests
function error_tests(s, now, tried)
    ranked = strongest_first(now.steady)
    fits = (best = ranked[1:min(1, end)], close = filter(r -> 1.5 in r.gaps, ranked), long = filter(r -> all(>=(LONG_GAP), r.gaps), ranked))
    chosen, skipped, needed = NamedTuple[], NamedTuple[], Dict{NamedTuple,Vector{Vector{Float64}}}()
    for role in keys(fits)
        used = [[now.best.gaps]; [c.r.gaps for c in chosen]]     # whole layouts, so none is used twice
        picked = false
        for r in fits[role]
            role != :best && r.gaps in used && continue
            tests = Dict(kind => look_at_test(now, kind, r, tried) for kind in keys(now.setups))
            if any(t -> t[1] == :failed, values(tests))
                push!(skipped, (; role, r))
                continue
            end
            for (answer, options) in values(tests)
                answer == :run && push!(get!(needed, options, Vector{Float64}[]), r.gaps)
            end
            push!(chosen, (; role, r, tests))
            picked = true
            break
        end
        if !picked
            names = isempty(skipped) ? "" : ". Unsteady or failed in a test: " * join(unique(label(x.r.gaps) for x in skipped), "; ")
            what = (best = "the best layout is not steady in every test", close = "no other steady layout with a 1.5D gap is left",
                    long = "no steady layout with every gap at least $(LONG_GAP)D is left")[role]
            return (; stop = "the error size could not be measured, because " * what * names, needed, chosen, skipped)
        end
    end
    return (; stop = nothing, needed, chosen, skipped)
end

# Works out the error size with D.M.'s layout_error and saves it with everything it came from
function save_error(s, now, tests)
    file = error_file(s.runs_dir, s.tank)
    mkpath(dirname(file))
    ispath(file) && error("$file already exists")
    percents = Float64[]
    lines = ["test,gaps,normal,half_step,finer_grid,tank_$(s.check_tank)D,percent"]
    for c in tests.chosen
        half, fine, tall = (c.tests[kind][2] for kind in (:half, :fine, :tall))
        push!(percents, layout_error(c.r.total, half, fine, tall, now.best.total))
        push!(lines, join((c.role, label(c.r.gaps), c.r.total, half, fine, tall, last(percents)), ","))
    end
    for x in tests.skipped; push!(lines, "skipped $(x.role) layout: unsteady or failed in a test,$(label(x.r.gaps)),,,,,"); end
    push!(lines, "fine_grid,,,,,,$(s.fine_grid)", "main_tank,,,,,,$(s.tank)", "check_tank,,,,,,$(s.check_tank)", "error_size,,,,,,$(maximum(percents))")
    write(file, join(lines, "\n") * "\n")
    println("\nError size: ", round(maximum(percents), sigdigits=4), "%   (saved in ", file, ")")
end

# ---------- deciding what to run next ----------

# Layouts one 0.25D step from the best few (after a map) and from the best even layout. The same-length
# even layout can have odd gaps like 4.375, so it is never a center. That keeps every step on the 0.25D grid
function near_the_best(s, now, tried)
    near = Vector{Float64}[]
    s.n == 2 && return near                     # its map already has 0.25D steps
    centers = filter(r -> all(x -> isinteger(4x), r.gaps), now.steady)
    even = highest(filter(r -> is_even(r.gaps), centers))
    if !((:search, :optimize) in tried)
        for r in first(strongest_first(centers), FEW), move in all_layouts(s.n - 1, -0.25:0.25:0.25)
            push!(near, r.gaps .+ move)
        end
    end
    even === nothing || push!(near, even.gaps .- 0.25, even.gaps .+ 0.25)
    return filter(g -> all(1.5 .<= g .<= s.gap_max), near)
end

# The next batch of runs (or a list of batches to run side by side), or a reason to stop. `tried` holds what this call has already started, so a
# layout that crashes is not started again and again.
function next_batch(s, now, tried)
    n, steps = s.n, 1.5:0.5:s.gap_max
    batch(name, layouts; mode="layouts", options=(;)) = (; name, layouts, mode, options)
    new(layouts, done; options=(;)) = [g for g in unique(layouts) if !haskey(done, g) && !((options, g) in tried)]

    # 1. every even layout
    if n > 2
        todo = new([fill(g, n - 1) for g in steps], now.normal)
        isempty(todo) || return batch("even layouts", todo; mode="regular")
    end

    # 2. the search: a full map if it is small enough, otherwise the optimizer
    step = n == 2 ? 0.25 : 0.5
    size_of_map = big(length(1.5:step:s.gap_max))^(n - 1)
    on_map = count(g -> all(x -> isinteger((x - 1.5)/step), g), keys(now.normal))
    if !((:search, :map) in tried) && !((:search, :optimize) in tried)
        if size_of_map - on_map > s.max_runs
            (s.move_limit === nothing || s.regions === nothing) && return "the optimizer needs MOVE_LIMIT and REGIONS. Set them at the top of study.jl"
            return batch("optimizer", Vector{Float64}[]; mode="optimize")
        end
        todo = new(all_layouts(n - 1, 1.5:step:s.gap_max), now.normal)
        isempty(todo) || return batch("map of every layout", todo; mode="map")
    end
    isempty(now.steady) && isempty(now.normal) && return "no layout has finished"
    s.ustar == MAIN_USTAR || return "U* is not $MAIN_USTAR, so unsteady layouts are not rerun and there is no verdict"

    unwritten = missing_rules()
    small_steps = near_the_best(s, now, tried)
    if n == 3 && s.error_size === nothing && isempty(unwritten) && !isempty(now.steady)
        # 3a. Most reruns need the error cutoff. The long-gap checks do not.
        todo = new(small_steps, now.normal)
        isempty(todo) || return batch("0.25D steps around the best", todo)
        # AI-written (Codex, 2026-12-26); reviewed by D.M. on YYYY-MM-DD
        pending = pending_long_gaps(now.normal, now.long, s.gap_max)
        if !isempty(pending)
            options = (; tmax=LONG)
            todo = new(pending, now.long; options)
            isempty(todo) || return batch("long gaps before error checks", todo; options)
            return "missing long-gap rerun results at t = $LONG for " * join(label.(pending), ", ")
        end
        # end AI-written
        tests = error_tests(s, now, tried)
        tests.stop === nothing || return tests.stop
        isempty(tests.needed) || return [batch("error size: " * join(("$k=$v" for (k, v) in pairs(options)), " "), layouts; options) for (options, layouts) in tests.needed]
        save_error(s, now, tests)
        return :look_again
    end

    # 3. longer reruns of unsteady layouts
    long = (; tmax=LONG)
    unsteady = new([g for (g, r) in now.normal if !r.steady], now.long; options=long)
    if !isempty(unsteady) && now.n_unsteady <= RERUN_ALL_LIMIT
        return batch("longer reruns of every unsteady layout", unsteady; options=long)
    end
    can_compare = s.error_size !== nothing && isempty(unwritten)
    if !isempty(unsteady) && can_compare
        todo = filter(g -> !isempty(reasons(s, now, g; tmax=600)), unsteady)
        isempty(todo) || return batch("longer reruns of unsteady layouts that matter", todo; options=long)
    end

    # 4. 0.25D steps around the best few after a map, and around the best even layout
    todo = new(small_steps, now.normal)
    isempty(todo) || return batch("0.25D steps around the best", todo)

    # 5. the even layout with the same total length as the best irregular one
    if now.same_length !== nothing
        todo = new([now.same_length], now.normal)
        isempty(todo) || return batch("even layout as long as the best irregular one", todo)
    end

    # everything after this needs the error size and D.M.'s rules
    s.error_size === nothing && return "there is no error_size, so there are no rechecks and no verdict. Run study(3) first, which measures it"
    isempty(unwritten) || return "these rules in study_rules.jl are not written yet: " * join(unwritten, ", ")
    now.best === nothing && return "no layout is steady"

    # 6. rechecks on the finer grid and in the taller tank, and the half step for the best layout.
    # D.M.: an unsteady recheck is rerun up to t = 1200. If it is still unsteady, there is no verdict
    chosen = recheck_list(s, now).chosen
    side_by_side = NamedTuple[]
    for (name, kind, rows) in (("recheck: finer grid", :fine, [chosen; now.best]), ("recheck: $(s.check_tank)D tank", :tall, [chosen; now.best]),
                               ("recheck: half step", :half, [now.best]))
        needed = Dict{NamedTuple,Vector{Vector{Float64}}}()
        for r in unique(r -> r.gaps, rows)
            answer, options = look_at_test(now, kind, r, tried)
            answer == :run && push!(get!(needed, options, Vector{Float64}[]), r.gaps)
        end
        for (options, layouts) in needed
            push!(side_by_side, batch(name * (haskey(options, :tmax) ? ", up to t = $LONG" : ""), layouts; options))
        end
    end
    isempty(side_by_side) || return side_by_side
    return nothing                                             # everything is finished
end

# ---------- starting runs ----------

# true if a sweep is already going in another terminal
sweep_running() = success(pipeline(`pgrep -f run_sweep.jl`; stdout=devnull))

# Start several batches side by side, sharing the workers. One at a time if there are too few workers.
# Gives back the layouts that crashed in each batch
function start_all(s, batches)
    share = [isempty(b.layouts) ? s.workers : min(s.workers, length(b.layouts)) for b in batches]
    while sum(share) > s.workers && maximum(share) > 1
        share[argmax(share)] -= 1
    end
    asyncmap((b, w) -> start(s, b, w), batches, share; ntasks = sum(share) > s.workers ? 1 : length(batches))
end

function start(s, batch, n_workers)
    what = batch.mode == "layouts" ? [join(label.(batch.layouts), "; ")] : batch.mode == "regular" ? ["0.5"] :
           batch.mode == "map" ? [s.n == 2 ? "0.25" : "0.5"] : [string(s.move_limit)]
    settings = (; tank=s.tank, batch.options..., gap_max=s.gap_max)          # a tank in batch.options wins
    batch.mode == "optimize" && (settings = (; settings..., regions=s.regions))
    options = ["$k=$v" for (k, v) in pairs(settings)]
    workers = n_workers > 1 ? `-p $n_workers` : ``
    command = `$(Base.julia_cmd()) $workers --project=$(@__DIR__) $(joinpath(@__DIR__, "run_sweep.jl")) $(batch.mode) $(s.ustar) $(s.n) $what $options`
    println("\n=== ", batch.name, isempty(batch.layouts) ? "" : ": $(length(batch.layouts)) new runs", " (", Dates.format(now(), "e HH:MM"), ") ===")
    # each worker prints a few lines per run. Those are left out, because everything is saved in files
    crashed = String[]
    open(addenv(command, "RUNS_DIR" => s.runs_dir)) do io
        for line in eachline(io)
            startswith(lstrip(line), "From worker") && continue
            println(line)
            found = match(r"^FAILED ([\d. ]+): ", line)       # run_sweep.jl prints this for each crash
            found === nothing || push!(crashed, found[1])
        end
    end
    return unique(crashed)
end

# ---------- the report ----------

"Compare a with b using D.M.'s verdict, or say why there is none."
function compare(s, now, a, b, blockers)
    (a === nothing || b === nothing) && return (; answer = :no_verdict, why = "one of the two has no steady run")
    isempty(blockers) || return (; answer = :no_verdict, why = "an unsteady layout still matters: " * join(blockers, "; "))
    now.own_error === nothing && return (; answer = :no_verdict, why = "the best layout's own error size could not be worked out")
    totals(r) = (; normal = r.total, fine = now.recheck(:fine, r), tall = now.recheck(:tall, r))
    answer = verdict(totals(a), totals(b), now.best.total, now.error_here)
    answer in (:a_wins, :b_wins, :tie, :no_verdict) || error("verdict in study_rules.jl returned $answer")
    return (; answer, why = "")
end

function finish(s, now, stopped, failed)
    comparing = stopped === nothing
    unsteady = sort([r for r in values(now.layouts) if !r.steady]; by = r -> r.gaps)
    why = comparing ? [reasons(s, now, r.gaps; tmax=r.tmax) for r in unsteady] : [String[] for _ in unsteady]
    # an unsteady irregular layout blocks both comparisons. An even one blocks only the first,
    # unless it is the same-length layout, which is then missing from the second anyway
    matters = [(r, w) for (r, w) in zip(unsteady, why) if !isempty(w)]
    names(list) = [label(r.gaps) * " (" * join(w, ", ") * ")" for (r, w) in list]
    same = now.same_length === nothing ? nothing : get(now.layouts, now.same_length, nothing)
    same = same === nothing || !same.steady ? nothing : same
    none = (; answer = :no_verdict, why = something(stopped, ""))
    against_even = s.n == 2 || !comparing ? none : compare(s, now, now.irregular, now.even, names(matters))
    against_same = s.n == 2 || !comparing ? none : compare(s, now, now.irregular, same, names(filter(m -> !is_even(m[1].gaps), matters)))
    checked = comparing ? recheck_list(s, now) : (; chosen = NamedTuple[], left_out = NamedTuple[], close = NamedTuple[])
    result = (; s.n, s.ustar, finished = comparing, stopped, best_even = now.even, best_irregular = now.irregular, same_length_even = same,
                irregular_vs_best_even = against_even, irregular_vs_same_length = against_same, error_size = now.error_here,
                within_error = checked.close, rechecked = checked.chosen, not_rechecked = checked.left_out,
                unsteady = [(; r.gaps, r.total, r.tmax, why = w) for (r, w) in zip(unsteady, why)], failed)
    folder = mkpath(study_folder(s.runs_dir, s.n, s.ustar, s.tank))
    file = joinpath(folder, "report_" * Dates.format(Dates.now(), "yyyy-mm-dd_HHMMSS") * ".md")
    ispath(file) && error("$file already exists")
    write(file, report(s, now, result))
    println("\n", read(file, String), "\nSaved ", file)
    return (; result..., file)
end

function report(s, now, r)
    io = IOBuffer()
    show4(x) = x === nothing ? "none" : string(round(x, sigdigits=4))
    found = s.n >= 4 ? "best found" : "best"
    println(io, "# Study of ", s.n, " harvesters at U* = ", s.ustar, ", ", s.tank, "D tank\n")
    println(io, "Made ", Dates.format(Dates.now(), "yyyy-mm-dd HH:MM"), " by sim/study.jl from saved runs. Gaps from 1.5D to ", s.gap_max, "D.\n")
    r.stopped === nothing || println(io, "**NOT FINISHED:** ", r.stopped, ".\n")
    println(io, "Layouts run: ", length(now.normal), ". Steady: ", length(now.steady), ". Not steady: ", length(r.unsteady), ". Failed: ", length(r.failed), ".\n")
    if r.error_size !== nothing
        println(io, "Error size used: ", show4(r.error_size), "% (given: ", show4(s.error_size), "%, from this row's own best layout: ",
                now.own_error === nothing ? "not worked out" : show4(now.own_error) * "%", ").\n")
    end

    println(io, "## Layouts\n\n| Layout | Gaps (D) | Total power | Power per harvester | Power at each position, front to back | Longest time allowed |\n|---|---|---|---|---|---|")
    line(name, x) = x === nothing ? println(io, "| ", name, " | none steady | | | | |") :
        println(io, "| ", name, " | ", label(x.gaps), " | ", show4(x.total), " | ", show4(x.total/s.n), " | ", join(show4.(x.power), ", "), " | ", x.tmax, " |")
    if s.n == 2
        line(uppercasefirst(found), now.best)
    else
        line(uppercasefirst(found) * " irregular", r.best_irregular)
        line(uppercasefirst(found) * " even", r.best_even)
        line("Even, same total length", r.same_length_even)
        println(io, "\n## Irregular against even\n\n| Against | Irregular is ahead by | Percent of the best total | Verdict |\n|---|---|---|---|")
        words = Dict(:a_wins => "irregular wins", :b_wins => "even wins", :tie => "tie", :no_verdict => "no verdict")
        for (name, other, v) in (("the $found even layout", r.best_even, r.irregular_vs_best_even), ("the even layout of the same length", r.same_length_even, r.irregular_vs_same_length))
            ahead = r.best_irregular === nothing || other === nothing ? nothing : r.best_irregular.total - other.total
            println(io, "| ", name, " | ", show4(ahead), " | ", ahead === nothing ? "" : string(round(100ahead/now.best.total, digits=2)) * "%", " | ",
                    words[v.answer], isempty(v.why) ? "" : ": " * v.why, " |")
        end
    end

    if s.n == 3 && isfile(error_file(s.runs_dir, s.tank)) && s.ustar == MAIN_USTAR
        println(io, "\n## How the error size was measured\n\n| Test layout | Gaps (D) | Normal | Half step | Finer grid | $(s.check_tank)D tank | Error size |\n|---|---|---|---|---|---|---|")
        for line in Iterators.drop(eachline(error_file(s.runs_dir, s.tank)), 1)
            c = split(line, ',')
            c[1] in ("fine_grid", "main_tank", "check_tank", "error_size") && continue
            short(x) = isempty(x) ? "" : show4(parse(Float64, x))
            println(io, "| ", c[1], " | ", c[2], " | ", join(short.(c[3:6]), " | "), " | ", isempty(c[7]) ? "" : short(c[7]) * "%", " |")
        end
    end

    println(io, "\n## Warnings\n")
    warned = false
    for (name, x) in (("irregular", r.best_irregular), ("even", r.best_even)), (limit, word) in ((s.gap_max, "largest"), (1.5, "smallest"))
        if x !== nothing && limit in x.gaps
            println(io, "- The ", found, " ", name, " layout (", label(x.gaps), ") has a gap at the ", word, " limit, ", limit, "D. It is at the edge, not a proven best.",
                    word == "largest" ? " To search further, use gap_max=16." : "")
            warned = true
        end
    end
    for u in r.unsteady
        isempty(u.why) || (println(io, "- UNSTEADY and still matters: ", label(u.gaps), ", ", join(u.why, ", "), "."); warned = true)
    end
    isempty(r.failed) || (println(io, "- FAILED: ", join(r.failed, " | "), "."); warned = true)
    warned || println(io, "None.")

    if !isempty(r.rechecked)
        println(io, "\n## Rechecks\n\nTotal power. \"none\" means that run was missing, or still unsteady at t = $LONG.\n\n| Gaps (D) | Normal | Grid ", s.fine_grid, " | ", s.check_tank, "D tank | Half step |\n|---|---|---|---|---|")
        for x in r.rechecked
            println(io, "| ", label(x.gaps), " | ", show4(x.total), " | ", show4(now.recheck(:fine, x)), " | ", show4(now.recheck(:tall, x)), " | ",
                    x.gaps == now.best.gaps ? show4(now.recheck(:half, x)) : "not needed", " |")
        end
    end
    if !isempty(r.within_error)
        println(io, "\n## Within the error size of the best\n")
        for x in sort(r.within_error; by = x -> -x.total)
            println(io, "- ", label(x.gaps), ": ", show4(x.total), any(y -> y.gaps == x.gaps, r.not_rechecked) ? " (not rechecked, over the limit of $RECHECK_LIMIT)" : "")
        end
    end
    if !isempty(r.unsteady)
        println(io, "\n## Unsteady layouts, never ranked\n")
        for u in r.unsteady
            println(io, "- ", label(u.gaps), ": stopped at t = ", u.tmax, u.tmax == 600 && s.ustar == MAIN_USTAR ? " (not rerun)" : "")
        end
    end
    return String(take!(io))
end

"""
    study(n; ustar=4.752, gap_max=12.0, error_size=nothing, max_runs=500, preview=false)

Find the best layout for n harvesters, running whatever is not finished yet, and save a report in
final_runs/study_n<n>_U<ustar>_height<tank>D/. `gap_max` limits each gap, not the whole row. `error_size` is a percent of
the best total. Leave it out to use the measured one: study(3) measures and saves it, and the other rows
read it. Without one there is no verdict. `preview=true` shows the plan and starts nothing.
`workers` is how many runs go at once, and `fine_grid` is the grid size for the rechecks.
`tank`, `check_tank`, `move_limit` and `regions` normally come from the settings at the top of this file.
"""
function study(n; ustar=4.752, gap_min=1.5, gap_max=12.0, error_size=nothing, max_runs=500, preview=false,
               workers=10, fine_grid=32, runs_dir=RUNS, check_running=true,
               tank=MAIN_TANK, check_tank=CHECK_TANK, move_limit=MOVE_LIMIT, regions=REGIONS)
    n in 2:8 || error("n must be from 2 to 8")
    gap_min == 1.5 || error("only gap_min=1.5 works for now, because run_sweep.jl always starts at 1.5")
    gap_max > gap_min || error("gap_max must be bigger than gap_min")
    error_size === nothing || error_size > 0 || error("error_size is a percent and must be above 0")
    for t in (tank, check_tank); t === nothing || (t isa Int && t > 0 && t % 4 == 0) || error("tank heights must be multiples of 4"); end
    check_tank === nothing || check_tank > tank || error("CHECK_TANK must be taller than the main tank, $(tank)D")
    move_limit === nothing || move_limit >= 0 || error("MOVE_LIMIT is a percent and can't be negative")
    regions === nothing || (regions isa Int && regions > 0) || error("REGIONS must be a whole number, at least 1")
    given_error = error_size                       # kept apart, because error_size is filled in below
    measured() = given_error === nothing ? read_error(runs_dir, fine_grid, tank, check_tank) : given_error
    if preview
        error_size = measured()
        plan = make_plan(n, ustar; gap_max, max_runs, error_size, runs_dir, tank, check_tank, regions)
        print_plan(n, ustar, plan; error_size, max_runs, tank, check_tank, move_limit, regions)
        return plan
    end
    check_tank === nothing && error("set CHECK_TANK at the top of study.jl first. The tank test and the rechecks need it")
    n >= 4 && (move_limit === nothing || regions === nothing) && error("set MOVE_LIMIT and REGIONS at the top of study.jl first. The optimizer needs them")
    check_running && sweep_running() && error("a sweep is already running. Wait for it to finish, so two don't write to the same file")
    n >= 6 && isempty(read_sweep(n - 1, ustar; tank, runs_dir)) && error("run study($(n - 1)) first, because this search builds on it")
    s = (; n, ustar=float(ustar), gap_max=float(gap_max), error_size, max_runs, workers, fine_grid, runs_dir, tank, check_tank, move_limit, regions)
    tried = Set{Any}()
    failed = String[]
    while true
        s = (; s..., error_size = measured())
        now = look(s)
        next = next_batch(s, now, tried)
        next === :look_again && continue
        next isa Union{Nothing,String} && return finish(s, now, next, failed)
        batches = next isa NamedTuple ? [next] : next
        crashes = start_all(s, batches)
        for (batch, crashed) in zip(batches, crashes)
            batch.mode in ("map", "optimize") && push!(tried, (:search, Symbol(batch.mode)))
            for g in batch.layouts; push!(tried, (batch.options, g)); end
            done = read_sweep(n, ustar; runs_dir, tank, batch.options...)
            lost = [label(g) for g in batch.layouts if !haskey(done, g)]
            if batch.mode == "optimize"     # study doesn't know the optimizer's list, so use what the sweep printed
                lost = filter(g -> !any(startswith(g * " ("), failed), crashed)
            end
            append!(failed, [g * " (" * batch.name * ")" for g in lost])
        end
    end
end
# end AI-written
