# AI-written (Claude Code, 2026-12-24); reviewed by D.M. on YYYY-MM-DD
# The manager: finds the best layout for n harvesters by calling run_sweep.jl and reading its results.
#
# From the repo root:
#   julia +1.11.9 --project=sim -e 'include("sim/study.jl"); study(3; preview=true)'     show the plan only
#   julia +1.11.9 --project=sim -e 'include("sim/study.jl"); study(3)'                    before the error size is known
#   julia +1.11.9 --project=sim -e 'include("sim/study.jl"); study(3; error_size=...)'    everything
# The preview only reads files. It never starts a simulation or creates a folder.
# If study stops, start it again with the same command. Every finished run is reused.
#
# What decides a winner is in study_rules.jl, written by D.M. This file only makes run lists, starts
# run_sweep.jl, reads what it saved, and writes the report.
using Dates
include("optimizer.jl")   # for all_layouts
include("row.jl")         # for D.M.'s window_powers and Harvester
include(get(ENV, "RULES_FILE", "study_rules.jl"))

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

# ---------- what is known so far ----------

const MAIN_USTAR = 4.752        # D.M.: main results use this U*. Others are never rerun, and get no verdict
const RERUN_ALL_LIMIT = 10      # D.M.: with this many unsteady layouts or fewer, rerun them all
const RECHECK_LIMIT = 5         # D.M.: the most layouts to recheck
const LONG = 1200               # D.M.: how long the reruns may last
const FEW = 3                   # how many of the best layouts get 0.25D steps around them

is_even(gaps) = allequal(gaps)
label(gaps) = join(gaps, " ")
highest(rows) = isempty(rows) ? nothing : argmax(r -> r.total, rows)
missing_rules() = [name for (name, answer) in (
    ("cutoff", cutoff(1.0, 5.0)), ("row_totals", row_totals([[1.0, 1, 1, 1], [1.0, 1, 1, 1]])),
    ("might_win", might_win([1.0, 1, 1, 1], 0.5)), ("still_rising", still_rising([1.0, 1, 1, 1])),
    ("layout_error", layout_error(1.0, 1.0, 1.0, 1.0, 1.0)),
    ("verdict", verdict((normal=1.0, fine=1.0, tall=1.0), (normal=1.0, fine=1.0, tall=1.0), 1.0, 5.0))) if answer === nothing]

# The last windows (at most 4) of an unsteady run, as row totals, from its saved files
const WINDOWS_READ = Dict{String,Any}()
function last_totals(s, gaps; tmax)
    layouts = joinpath(sweep_folder(s.n, s.ustar; tmax, runs_dir=s.runs_dir), "layouts")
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
    read(; settings...) = inside(read_sweep(s.n, s.ustar; runs_dir=s.runs_dir, settings...))
    normal, long = read(), read(; tmax=LONG)
    # a steady normal run is used as it is. An unsteady one is replaced by its longer rerun, if there is one
    layouts = Dict(g => haskey(long, g) && !r.steady ? (; long[g]..., tmax=LONG) : (; r..., tmax=600) for (g, r) in normal)
    steady = [r for r in values(layouts) if r.steady]
    even = highest(filter(r -> is_even(r.gaps), steady))
    irregular = highest(filter(r -> !is_even(r.gaps), steady))
    best = highest(steady)
    # rounded to 4 places for the file name. Row.jl then puts each harvester on the nearest grid cell
    same_length = irregular === nothing ? nothing : fill(round(sum(irregular.gaps)/(s.n - 1), digits=4), s.n - 1)
    # rechecks, each found with the same time limit as the layout's normal result
    setups = (fine = (; grid=s.fine_grid), tall = (; tank=32), half = (; dt=0.5))
    rechecks = Dict((kind, tmax) => read(; setups[kind]..., tmax) for kind in keys(setups) for tmax in (600, LONG))
    # total power in a recheck, or nothing if it is unsteady or missing
    function recheck(kind, r)
        found = get(rechecks[(kind, r.tmax)], r.gaps, nothing)
        return found === nothing || !found.steady ? nothing : found.total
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
    always = [now.irregular, now.even]
    now.same_length === nothing || push!(always, get(now.layouts, now.same_length, nothing))
    always = unique(r -> r.gaps, filter(r -> r !== nothing && r.steady, always))
    close = filter(r -> r.total >= cutoff(now.best.total, now.error_here), now.steady)
    others = sort(filter(r -> !(r.gaps in [a.gaps for a in always]), close); by = r -> -r.total)
    room = max(0, RECHECK_LIMIT - length(always))
    return (; chosen = [always; first(others, room)], left_out = collect(Iterators.drop(others, room)), close)
end

# ---------- deciding what to run next ----------

# The next batch of runs, or a reason to stop. `tried` holds what this call has already started, so a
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
            s.error_size === nothing && return "the optimizer needs error_size. Measure it with 3 harvesters first"
            return batch("optimizer", Vector{Float64}[]; mode="optimize")
        end
        todo = new(all_layouts(n - 1, 1.5:step:s.gap_max), now.normal)
        isempty(todo) || return batch("map of every layout", todo; mode="map")
    end
    isempty(now.steady) && isempty(now.normal) && return "no layout has finished"
    s.ustar == MAIN_USTAR || return "U* is not $MAIN_USTAR, so unsteady layouts are not rerun and there is no verdict"

    # 3. longer reruns of unsteady layouts
    long = (; tmax=LONG)
    unsteady = new([g for (g, r) in now.normal if !r.steady], now.long; options=long)
    if !isempty(unsteady) && now.n_unsteady <= RERUN_ALL_LIMIT
        return batch("longer reruns of every unsteady layout", unsteady; options=long)
    end
    unwritten = missing_rules()
    can_compare = s.error_size !== nothing && isempty(unwritten)
    if !isempty(unsteady) && can_compare
        todo = filter(g -> !isempty(reasons(s, now, g; tmax=600)), unsteady)
        isempty(todo) || return batch("longer reruns of unsteady layouts that matter", todo; options=long)
    end

    # 4. 0.25D steps around the best few after a map, and around the best even layout. The same-length
    # even layout can have odd gaps like 4.375, so it is never a center. That keeps every step on the 0.25D grid
    if n > 2
        near = Vector{Float64}[]
        centers = filter(r -> all(x -> isinteger(4x), r.gaps), now.steady)
        even = highest(filter(r -> is_even(r.gaps), centers))
        if !((:search, :optimize) in tried)
            for r in first(sort(centers; by = r -> -r.total), FEW), move in all_layouts(n - 1, -0.25:0.25:0.25)
                push!(near, r.gaps .+ move)
            end
        end
        even === nothing || push!(near, even.gaps .- 0.25, even.gaps .+ 0.25)
        todo = new(filter(g -> all(1.5 .<= g .<= s.gap_max), near), now.normal)
        isempty(todo) || return batch("0.25D steps around the best", todo)
    end

    # 5. the even layout with the same total length as the best irregular one
    if now.same_length !== nothing
        todo = new([now.same_length], now.normal)
        isempty(todo) || return batch("even layout as long as the best irregular one", todo)
    end

    # everything after this needs the error size and D.M.'s rules
    s.error_size === nothing && return "there is no error_size, so there are no rechecks and no verdict"
    isempty(unwritten) || return "these rules in study_rules.jl are not written yet: " * join(unwritten, ", ")
    now.best === nothing && return "no layout is steady"

    # 6. rechecks on the finer grid and in the 32D tank, then the half step for the best layout
    chosen = recheck_list(s, now).chosen
    for (name, kind, rows) in (("recheck: finer grid", :fine, [chosen; now.best]), ("recheck: 32D tank", :tall, [chosen; now.best]),
                               ("recheck: half step", :half, [now.best])), tmax in (600, LONG)
        options = tmax == 600 ? now.setups[kind] : (; now.setups[kind]..., tmax)
        todo = new([r.gaps for r in rows if r.tmax == tmax], now.rechecks[(kind, tmax)]; options)
        isempty(todo) || return batch(name, todo; options)
    end
    return nothing                                             # everything is finished
end

# ---------- starting runs ----------

# true if a sweep is already going in another terminal
sweep_running() = success(pipeline(`pgrep -f run_sweep.jl`; stdout=devnull))

function start(s, batch)
    what = batch.mode == "layouts" ? [join(label.(batch.layouts), "; ")] : batch.mode == "regular" ? ["0.5"] :
           batch.mode == "map" ? [s.n == 2 ? "0.25" : "0.5"] : [string(s.error_size)]
    options = ["$k=$v" for (k, v) in pairs((; batch.options..., gap_max=s.gap_max))]
    workers = s.workers > 1 ? `-p $(s.workers)` : ``
    command = `$(Base.julia_cmd()) $workers --project=$(@__DIR__) $(joinpath(@__DIR__, "run_sweep.jl")) $(batch.mode) $(s.ustar) $(s.n) $what $options`
    println("\n=== ", batch.name, isempty(batch.layouts) ? "" : ": $(length(batch.layouts)) new runs", " (", Dates.format(now(), "e HH:MM"), ") ===")
    # each worker prints a few lines per run. Those are left out, because everything is saved in files
    open(addenv(command, "RUNS_DIR" => s.runs_dir)) do io
        for line in eachline(io)
            startswith(lstrip(line), "From worker") || println(line)
        end
    end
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
    folder = mkpath(joinpath(s.runs_dir, "study_n$(s.n)_U$(s.ustar)"))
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
    println(io, "# Study of ", s.n, " harvesters at U* = ", s.ustar, "\n")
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
        println(io, "\n## Rechecks\n\nTotal power. \"none\" means that run was unsteady or missing.\n\n| Gaps (D) | Normal | Grid ", s.fine_grid, " | 32D tank | Half step |\n|---|---|---|---|---|")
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
runs/study_n<n>_U<ustar>/. `gap_max` limits each gap, not the whole row. `error_size` is a percent of
the best total. Without it there is no verdict. `preview=true` shows the plan and starts nothing.
`workers` is how many runs go at once, and `fine_grid` is the grid size for the rechecks.
"""
function study(n; ustar=4.752, gap_min=1.5, gap_max=12.0, error_size=nothing, max_runs=500, preview=false,
               workers=10, fine_grid=32, runs_dir=RUNS, check_running=true)
    n in 2:8 || error("n must be from 2 to 8")
    gap_min == 1.5 || error("only gap_min=1.5 works for now, because run_sweep.jl always starts at 1.5")
    gap_max > gap_min || error("gap_max must be bigger than gap_min")
    error_size === nothing || error_size > 0 || error("error_size is a percent and must be above 0")
    if preview
        plan = make_plan(n, ustar; gap_max, max_runs, runs_dir)
        print_plan(n, ustar, plan; error_size, max_runs)
        return plan
    end
    check_running && sweep_running() && error("a sweep is already running. Wait for it to finish, so two don't write to the same file")
    n >= 6 && isempty(read_sweep(n - 1, ustar; runs_dir)) && error("run study($(n - 1)) first, because this search builds on it")
    s = (; n, ustar=float(ustar), gap_max=float(gap_max), error_size, max_runs, workers, fine_grid, runs_dir)
    tried = Set{Any}()
    failed = String[]
    while true
        now = look(s)
        batch = next_batch(s, now, tried)
        batch isa NamedTuple || return finish(s, now, batch, failed)
        start(s, batch)
        batch.mode in ("map", "optimize") && push!(tried, (:search, Symbol(batch.mode)))
        for g in batch.layouts; push!(tried, (batch.options, g)); end
        done = read_sweep(n, ustar; runs_dir, batch.options...)
        append!(failed, [label(g) * " (" * batch.name * ")" for g in batch.layouts if !haskey(done, g)])
    end
end
# end AI-written
