# AI-written (Claude Code, 2026-12-27); reviewed by D.M. on YYYY-MM-DD
# Replays the optimizer on a finished map to see where it ends up from different starts (D.M.'s question).
# Every total is looked up in summary.csv. It never starts a simulation, and optimizer.jl is not changed.
#
#   julia +1.11.9 --project=sim sim/replay_optimizer.jl <2, 3, 4 or 5> [runs=<folder>] [file=<summary.csv>]
#
# 2 and 3 harvesters have a full map:
# Part 1, single climbs: one climb from every steady layout on the map. Where does each one end?
# Part 2, full searches: the whole optimizer, as for 4 and 5 harvesters (same regions, move limit and
#         first small step), from first grids with a 1D, 2D or 3D step that begin at different gaps.
# It prints counts and percents only. Whether they are good enough is for D.M. to decide.
#
# The 3-harvester map has 0.5D steps, so its smallest move here is 0.5D. For 2 harvesters it is 0.25D.
# The real searches for 4 and 5 go down to 0.25D.
#
# 4 and 5 harvesters (added 2026-12-28) have no full map, so only layouts that were really run can be used:
# Part 1, the real search again, from its own first grid. Each region it refined is a different start.
# Part 2, one climb from every steady layout. A climb that needs a layout that was never run is counted as
#         "can't tell", not guessed. The climbs that can be followed are mostly near where the real search
#         looked, so they are not a fair sample of every possible start.
include("study.jl")            # for optimizer.jl and D.M.'s settings: REGIONS, MOVE_LIMIT, MAIN_TANK, RUNS

const REPLAY_LO, REPLAY_HI = 1.5, 12.0

# gaps => total power, or -Inf if the run was not steady, as in run_sweep.jl
function saved_scores(file)
    scores = Dict{Vector{Float64},Float64}()
    for line in readlines(file)[2:end]
        c = split(line, ',')
        length(c) == 8 && c[3] in ("true", "false") || error("broken line in $file: $line")
        total = parse(Float64, c[2])
        scores[parse.(Float64, split(c[1]))] = c[3] == "true" && isfinite(total) ? total : -Inf
    end
    return scores
end

function replay(scores, n; step = n == 2 ? 0.25 : 0.5, regions=REGIONS, move_limit=MOVE_LIMIT)
    map_layouts = all_layouts(n - 1, REPLAY_LO:step:REPLAY_HI)
    missing_ = [g for g in map_layouts if !haskey(scores, g)]
    length(missing_) > length(map_layouts) ÷ 100 && error("the map is not finished: $(length(missing_)) of $(length(map_layouts)) layouts are missing")
    steady = [g for g in map_layouts if isfinite(get(scores, g, -Inf))]
    isempty(steady) && error("no steady layouts on the map")
    top = argmax(g -> scores[g], steady)                       # highest steady total on the map
    look_up(layouts) = [get(scores, g, -Inf) for g in layouts]  # a missing layout counts as a failed run
    below(g) = 100 * (1 - scores[g]/scores[top])               # percent below the map's highest
    search(; options...) = optimize_gaps(look_up, n - 1; lo=REPLAY_LO, hi=REPLAY_HI, smallest=step, error_size=move_limit, options...)

    climbs = [(; start = g, finish = search(; first_layouts=[g], starts=1, first_step=1.0).hills[1]) for g in steady]
    searches = NamedTuple[]
    for big in (1.0, 2.0, 3.0), first_gap in REPLAY_LO:step:(REPLAY_LO + big - step)
        r = search(; first_layouts=all_layouts(n - 1, first_gap:big:REPLAY_HI), big, first_step=min(1.0, big/2), starts=regions)
        push!(searches, (; big, first_gap, best = isfinite(r.score) ? r.best : nothing, layouts = length(r.tried), hills = r.hills))
    end
    return (; map_layouts, missing_, steady, top, scores, below, climbs, searches)
end

# ---------- 4 and 5 harvesters ----------
struct NeverRun <: Exception; gaps::Vector{Float64}; end

# the first grids run_sweep.jl used: 2D steps from 1.5D for 4 harvesters, 3D steps from 2D for 5
real_grid(n) = n == 4 ? (; big=2.0, first_gap=1.5) : (; big=3.0, first_gap=2.0)

function replay_unfinished(scores, n; grid=real_grid(n), smallest=0.25, regions=REGIONS, move_limit=MOVE_LIMIT)
    look_up(layouts) = [haskey(scores, g) ? scores[g] : throw(NeverRun(g)) for g in layouts]
    search(; options...) = optimize_gaps(look_up, n - 1; lo=REPLAY_LO, hi=REPLAY_HI, smallest, error_size=move_limit, options...)
    on_grid(g) = all(x -> isinteger(x/smallest), g)            # the same-length even layout can be off the grid
    steady = sort([g for g in keys(scores) if isfinite(scores[g]) && on_grid(g)])
    top = argmax(g -> scores[g], steady)
    below(g) = 100 * (1 - scores[g]/scores[top])
    first_layouts = all_layouts(n - 1, grid.first_gap:grid.big:REPLAY_HI)
    real(first_step) = search(; first_layouts, grid.big, first_step, starts=regions)
    r = real(1.0)
    starts = real(smallest/10).hills                           # a step too small to move, so these are the starts
    climbs = map(steady) do g
        finish = try search(; first_layouts=[g], starts=1, first_step=1.0).hills[1] catch e; e isa NeverRun ? nothing : rethrow() end
        (; start = g, finish)
    end
    return (; steady, top, scores, below, starts, ends = r.hills, best = r.best, used = length(r.tried), climbs)
end

function show_unfinished(r)
    println(length(r.scores), " layouts were run: ", count(isfinite, values(r.scores)), " steady, ", count(!isfinite, values(r.scores)), " not steady")
    println("Highest steady total found: ", label(r.top))
    println("\n1. THE REAL SEARCH AGAIN, which used ", r.used, " layouts, all of them saved")
    println(count(==(r.top), r.ends), " of ", length(r.ends), " regions ended at the highest found. There were ", length(unique(r.ends)), " different end layouts")
    println(rpad("started at", 22), rpad("ended at", 22), "below the highest found")
    for (a, b) in zip(r.starts, r.ends); println(rpad(label(a), 22), rpad(label(b), 22), percent(r.below(b))); end
    known = [c for c in r.climbs if c.finish !== nothing]
    println("\n2. SINGLE CLIMBS, one from each steady layout")
    println(length(known), " of ", length(r.climbs), " climbs can be followed to the end. The other ", length(r.climbs) - length(known), " need a layout that was never run")
    println(count(c -> c.finish == r.top, known), " of those ", length(known), " ended at the highest found")
    ends = Dict{Vector{Float64},Int}()
    for c in known; ends[c.finish] = get(ends, c.finish, 0) + 1; end
    println(rpad("ended at", 22), rpad("climbs", 9), "below the highest found")
    ranked = sort(collect(ends); by = e -> (-e[2], r.below(e[1])))
    for (g, count) in first(ranked, 15); println(rpad(label(g), 22), rpad(count, 9), percent(r.below(g))); end
    length(ranked) > 15 && println("... and ", length(ranked) - 15, " more, all in climbs.csv")
end

function save_unfinished(r, folder)
    mkpath(folder)
    row(a, b) = join((label(a), r.scores[a], (b === nothing ? ("can't tell", "", "") : (label(b), r.scores[b], r.below(b)))...), ",")
    for (name, pairs) in (("regions.csv", zip(r.starts, r.ends)), ("climbs.csv", [(c.start, c.finish) for c in r.climbs]))
        write(joinpath(folder, name), join(["start,start_total,end,end_total,percent_below_highest_found"; [row(a, b) for (a, b) in pairs]], "\n") * "\n")
    end
end

percent(x) = string(round(x + 0.0, digits=2), "%")

function show_replay(r, n)
    println(length(r.map_layouts), " layouts on the map: ", length(r.steady), " steady, ", length(r.map_layouts) - length(r.steady) - length(r.missing_),
            " not steady, ", length(r.missing_), " missing")
    println("Highest steady total on the map: ", label(r.top))
    println("\n1. SINGLE CLIMBS, one from each steady layout")
    ends = Dict{Vector{Float64},Int}()
    for c in r.climbs; ends[c.finish] = get(ends, c.finish, 0) + 1; end
    println(get(ends, r.top, 0), " of ", length(r.climbs), " climbs ended at the map's highest. There were ", length(ends), " different end layouts")
    println(rpad("ended at", 14), rpad("climbs", 9), "below the map's highest")
    ranked = sort(collect(ends); by = e -> (-e[2], r.below(e[1])))
    for (g, count) in first(ranked, 15); println(rpad(label(g), 14), rpad(count, 9), percent(r.below(g))); end
    length(ranked) > 15 && println("... and ", length(ranked) - 15, " more, all in climbs.csv")
    println("\n2. FULL SEARCHES with different first grids")
    println(count(s -> s.best == r.top, r.searches), " of ", length(r.searches), " searches found the map's highest")
    println(rpad("grid step", 11), rpad("first gap", 11), rpad("best found", 14), rpad("below highest", 15), rpad("layouts used", 14), "regions ending at the best found")
    for s in r.searches
        println(rpad("$(s.big)D", 11), rpad("$(s.first_gap)D", 11),
                s.best === nothing ? "nothing steady" : rpad(label(s.best), 14) * rpad(percent(r.below(s.best)), 15) * rpad(s.layouts, 14) *
                "$(count(==(s.best), s.hills)) of $(length(s.hills))")
    end
end

function save_replay(r, folder)
    mkpath(folder)
    open(joinpath(folder, "climbs.csv"), "w") do io
        println(io, "start,start_total,end,end_total,percent_below_highest")
        for c in r.climbs; println(io, join((label(c.start), r.scores[c.start], label(c.finish), r.scores[c.finish], r.below(c.finish)), ",")); end
    end
    open(joinpath(folder, "searches.csv"), "w") do io
        println(io, "grid_step,first_gap,best_found,percent_below_highest,layouts_used,regions,regions_ending_at_best")
        for s in r.searches
            s.best === nothing ? println(io, join((s.big, s.first_gap, "", "", s.layouts, length(s.hills), 0), ",")) :
                println(io, join((s.big, s.first_gap, label(s.best), r.below(s.best), s.layouts, length(s.hills), count(==(s.best), s.hills)), ","))
        end
    end
end

if abspath(PROGRAM_FILE) == @__FILE__
    words = filter(a -> !contains(a, '='), ARGS)
    options = filter(a -> contains(a, '='), ARGS)
    given = Dict(String.(split(o, '='; limit=2)) for o in options)
    length(words) == 1 && words[1] in ("2", "3", "4", "5") && all(in(("runs", "file")), keys(given)) ||
        error("usage: replay_optimizer.jl <2, 3, 4 or 5> [runs=<folder>] [file=<summary.csv>]")
    n = parse(Int, words[1])
    runs = get(given, "runs", RUNS)
    file = haskey(given, "file") ? given["file"] : joinpath(runs, "rise_sweep_n$(n)_U$(MAIN_USTAR)_height$(MAIN_TANK)D", "summary.csv")
    isfile(file) || error("$file does not exist")
    r = n <= 3 ? replay(saved_scores(file), n) : replay_unfinished(saved_scores(file), n)
    println("Settings: ", REGIONS, " regions, move limit ", MOVE_LIMIT, "%\nRead from ", file)
    n <= 3 ? show_replay(r, n) : show_unfinished(r)
    folder = joinpath(runs, "optimizer_replay_n$(n)_" * Dates.format(now(), "yyyy-mm-dd_HHMMSS"))
    n <= 3 ? save_replay(r, folder) : save_unfinished(r, folder)
    println("\nSaved the details in ", folder, ". No simulation was run")
end
# end AI-written
