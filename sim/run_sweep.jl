# AI-written (Claude, claude.ai, 2026-12-23); reviewed by D.M. on YYYY-MM-DD
# Runs many layouts at once, saves each one as it finishes, and never repeats a finished one.
# If it stops halfway, start it again with the same command and it carries on.
#
# It uses these functions, all in sim/row.jl:
#     harvester_at(ustar)                -> the harvester (M, C, K, Θ, Cp, R) at that tuning (D.M.)
#     run_and_save(gaps, h; runs_dir)    -> runs one row and saves it; returns (; folder, r, q)
# Each layout's own files go in final_runs/rise_sweep_.../layouts/.
#
# From the repo root, using 4 processor cores:
#   julia +1.11.9 -p 4 --project=sim sim/run_sweep.jl map      <ustar> <harvesters> <step>
#   julia +1.11.9 -p 4 --project=sim sim/run_sweep.jl regular  <ustar> <harvesters> <step>
#   julia +1.11.9 -p 4 --project=sim sim/run_sweep.jl layouts  <ustar> <harvesters> "2.0 3.0; 4.0 4.0"
#   julia +1.11.9 -p 4 --project=sim sim/run_sweep.jl optimize <ustar> <harvesters> <move limit>
# map tries every combination of gaps, regular only equal gaps (step 0.5 if left out), and layouts
# only the ones listed. <move limit> is a percent of the best total so far: the search moves to a
# neighbor only if it is better by more than that. It only steers the search. It is not the error
# size, which decides winners in study.jl (Claude Code, 2026-12-25).
#
# Options, added at the end of any command (Claude Code, 2026-12-24):
#   grid=32      cells per diameter             normally 16
#   dt=0.5       fraction of the normal step    normally 1
#   tank=32      tank height in diameters       normally 16
#   tmax=1200    longest a run may last         normally 600
#   gap_max=16   largest gap                    normally 12
#   regions=8    regions the optimizer refines  normally 5 from a finished 1D map, otherwise 3
# Any change to the first four goes in its own folder, for example rise_sweep_n3_U4.752_D32_dt0.5,
# so those runs never mix with the normal ones.
#
# Updated by Claude Code (Opus 5.6), 2026-12-24: a layout is ranked only if its run finished and
# was steady. Everything else scores -Inf, including unsteady rows loaded from an old summary.csv.
using Distributed, DelimitedFiles, Dates
const HERE = @__DIR__
include(joinpath(HERE, "optimizer.jl"))
const ROW_FILE = get(ENV, "ROW_FILE", joinpath(HERE, "row.jl"))
@everywhere include($ROW_FILE)

# one layout: run it, save it, and hand back one line's worth of results
@everywhere function sweep_one(gaps, ustar, layouts_dir, options)
    h = harvester_at(ustar)
    out = run_and_save(gaps, h; runs_dir=layouts_dir, options...)
    r, q = out.r, out.q
    k = r.ts .>= q.t_start
    return (; power = q.powers, steady = r.steady,
              amplitude = [amplitude(u[k]) for u in r.us],
              frequency = [frequency(r.ts[k], u[k]) for u in r.us])
end

# split the command into its main parts and its name=value options
words = filter(a -> !contains(a, '='), ARGS)
given = Dict(String.(split(a, '='; limit=2)) for a in ARGS if contains(a, '='))
length(words) in (3, 4) || error("usage: run_sweep.jl map|regular|layouts|optimize <ustar> <harvesters> [step, layouts or move limit] [options]")
mode, ustar, n = words[1], parse(Float64, words[2]), parse(Int, words[3])
mode in ("map", "regular", "layouts", "optimize") || error("unknown mode $mode")
n >= 2 || error("a sweep needs at least 2 harvesters")
for name in keys(given)
    name in ("grid", "dt", "tank", "tmax", "gap_max", "regions") || error("unknown option $name")
end
const GRID = parse(Int, get(given, "grid", "16"))       # cells per diameter
const DT   = parse(Float64, get(given, "dt", "1"))      # fraction of WaterLily's own step
const TANK = parse(Int, get(given, "tank", "16"))       # tank height in diameters
const TMAX = parse(Int, get(given, "tmax", "600"))      # longest a run may last
GRID % 8 == 0 && GRID > 0 || error("grid must be a multiple of 8")
0 < DT <= 1 || error("dt must be above 0 and at most 1")
TANK % 4 == 0 && TANK > 0 || error("tank must be a multiple of 4")
const OPTIONS = (D_cells = GRID, dt_scale = DT, tank_height = TANK * GRID, t_max = TMAX)
# what goes on the end of the folder name; empty for a normal run, so old folders keep their names
const SUFFIX = (GRID == 16 ? "" : "_D$GRID") * (DT == 1 ? "" : "_dt$DT") *
               (TANK == 16 ? "" : "_height$(TANK)D") * (TMAX == 600 ? "" : "_tmax$TMAX")

const LO = 1.5            # smallest gap, center to center, in diameters
const HI = parse(Float64, get(given, "gap_max", "12"))   # largest gap
folder = joinpath(get(ENV, "RUNS_DIR", "final_runs"), "rise_sweep_n$(n)_U$(ustar)$(SUFFIX)")

# how many regions the optimizer refines, or nothing for its usual number (Claude Code, 2026-12-25)
const REGIONS = haskey(given, "regions") ? parse(Int, given["regions"]) : nothing
REGIONS === nothing || REGIONS > 0 || error("regions must be at least 1")

# the 4th part: a list of layouts, or one number (a step or a move limit)
if mode == "layouts"
    length(words) == 4 || error("list the layouts in quotes, for example \"2.0 3.0; 4.0 4.0\"")
    chosen = [parse.(Float64, split(g)) for g in split(words[4], ';') if !isempty(strip(g))]
    for g in chosen
        length(g) == n - 1 || error("$n harvesters need $(n-1) gaps, but got: $g")
        all(LO .<= g .<= HI) || error("gaps must be from $LO to $HI, but got: $g")
    end
else
    extra = length(words) == 4 ? parse(Float64, words[4]) : (map = 1.0, regular = 0.5, optimize = 0.0)[Symbol(mode)]
    mode == "optimize" ? extra >= 0 || error("the move limit can't be negative") :
                         extra > 0 || error("the step must be above 0")
end
mkpath(folder)
file = joinpath(folder, "summary.csv")
const LAYOUTS = abspath(joinpath(folder, "layouts"))

key(g) = join(g, " ")
# the number used for ranking: the total power if the run was steady, otherwise -Inf (never wins)
rank_score(total, steady) = steady && isfinite(total) ? total : -Inf

# read a summary.csv into gaps => (total power, steady or not)
function load_summary(path)
    # Claude Code, 2026-12-25: a line cut off by a crash must not count as a finished layout
    text = read(path, String)
    lines = split(chomp(text), '\n')
    for (i, line) in enumerate(lines)
        c = split(rstrip(line, '\r'), ',')
        whole = length(c) == 8 && (i < length(lines) || endswith(text, '\n'))
        i == 1 || (whole = whole && !isempty(strip(c[1])) && tryparse(Float64, c[2]) !== nothing && strip(c[3]) in ("true", "false"))
        whole || error("line $i of $path is incomplete, probably because a run was stopped while saving. " *
                       "Nothing was started. Make a copy of the file, then fix or remove that line. " *
                       "The layout's own results may still be in the layouts folder")
    end
    rows = readdlm(path, ',', String; skipstart=1)
    return Dict(rows[i, 1] => (total = parse(Float64, rows[i, 2]), steady = strip(rows[i, 3]) == "true")
                for i in 1:size(rows, 1))
end

done = Dict{String,@NamedTuple{total::Float64, steady::Bool}}()   # every finished layout, steady or not
failed = Set{String}()                                            # layouts that crashed this time
if isfile(file) && countlines(file) > 1
    merge!(done, load_summary(file))
    println(length(done), " layouts already finished, skipping them (",
            count(d -> !d.steady, values(done)), " of them not steady, so not ranked)")
else
    open(file, "w") do io
        println(io, "gaps,total_power,steady,seconds,finished,power,amplitude,frequency")
    end
end

# run a list of layouts in parallel; return the ranking score of each
function run_many(layouts)
    todo = filter(g -> !haskey(done, key(g)), layouts)
    results = RemoteChannel(() -> Channel{Any}(length(todo) + 1))
    saver = @async for _ in 1:length(todo)
        g, r, sec = take!(results)
        if r isa Exception
            push!(failed, key(g))
            println("FAILED ", key(g), ": ", sprint(showerror, r)); continue
        end
        total = sum(r.power)
        open(file, "a") do io
            println(io, join([key(g), total, r.steady, round(sec, digits=1), now(),
                              join(r.power, " "), join(r.amplitude, " "), join(r.frequency, " ")], ","))
        end
        done[key(g)] = (total = total, steady = r.steady)
        println(rpad(key(g), 28), "total ", round(total, sigdigits=4), r.steady ? "" : "   NOT STEADY, not ranked")
    end
    pmap(todo) do g
        t = time()
        r = try sweep_one(g, ustar, LAYOUTS, OPTIONS) catch e; e end
        put!(results, (g, r, time() - t)); nothing
    end
    wait(saver)
    return [haskey(done, key(g)) ? rank_score(done[key(g)]...) : -Inf for g in layouts]
end

if mode == "map"
    run_many(all_layouts(n - 1, LO:extra:HI))
elseif mode == "regular"
    run_many([fill(g, n - 1) for g in LO:extra:HI])
elseif mode == "layouts"
    run_many(unique(chosen))
else
    # First grid (D.M.'s plan, 2026-12-24). A 1D grid is too many runs for 4 or more harvesters.
    # 4 harvesters: gaps 1.5, 3.5, 5.5, 7.5, 9.5, 11.5 (216 runs), then small moves of 1, 0.5, 0.25.
    # D.M., 2026-12-25: if the 1D map (gaps 1.5, 2.5 ... 11.5, 1331 runs) is finished, start from that
    # instead, with small moves of 0.5 and 0.25 around the best five regions
    # 5 harvesters: gaps 2, 5, 8, 11 (256 runs), then small moves of 1, 0.5, 0.25
    # 6 or more: even that is too many, so start from every even layout, plus the best layouts of
    # the row one shorter with one gap added at the back or front (run the shorter row first)
    first, big, first_step, starts = nothing, 1.0, 0.5, 3
    if n == 4
        map_1D = all_layouts(n - 1, LO:1.0:HI)
        missing_1D = count(g -> !haskey(done, key(g)), map_1D)
        if missing_1D <= length(map_1D) ÷ 100              # up to 1% may have crashed. Those are tried once more
            first, big, first_step, starts = map_1D, 1.0, 0.5, 5
            println("The 1D map is finished (", missing_1D, " missing), so refining its best regions")
        else
            big, first_step = 2.0, 1.0
            first = all_layouts(n - 1, LO:big:HI)
            println("The 1D map is not finished (", missing_1D, " missing), so starting from the 2D grid")
        end
    elseif n == 5
        big, first_step = 3.0, 1.0
        first = all_layouts(n - 1, 2.0:big:HI)
    elseif n >= 6
        shorter = joinpath(dirname(folder), "rise_sweep_n$(n-1)_U$(ustar)$(SUFFIX)", "summary.csv")
        (isfile(shorter) && countlines(shorter) > 1) || error("run the optimizer for $(n-1) harvesters at this ustar first")
        ranked = [(rank_score(d...), g) for (g, d) in load_summary(shorter)]
        filter!(x -> isfinite(x[1]), ranked)               # steady rows only
        isempty(ranked) && error("no steady layouts for $(n-1) harvesters to build on")
        top = [parse.(Float64, split(g)) for (_, g) in sort(ranked; rev=true)[1:min(3, end)]]
        first = [fill(g, n - 1) for g in LO:0.5:HI]
        for old in top, g in LO:1.0:HI
            push!(first, [old; g], [g; old])
        end
    end
    REGIONS === nothing || (starts = REGIONS)
    println("Refining up to ", starts, " regions, moving only for a gain above ", extra, "%")
    # optimizer.jl calls the move limit error_size
    r = optimize_gaps(run_many, n - 1; lo=LO, hi=HI, error_size=extra, first_layouts=first, big, first_step, starts)
    if isfinite(r.score)
        println("\nBest steady layout found: ", r.best, "   total ", r.score, "   layouts run: ", length(r.tried))
        println("Other good hills: ", r.hills)
    else
        println("\nNo best layout: none of the ", length(r.tried), " layouts tried was steady")
    end
end

# warn if the highest steady total, or the highest one with equal gaps, sits on a gap limit
function warn_edges(name, layouts)
    ranked = [(rank_score(done[g]...), g) for g in layouts if isfinite(rank_score(done[g]...))]
    isempty(ranked) && return
    g = maximum(ranked)[2]
    gaps = parse.(Float64, split(g))
    any(>=(HI), gaps) && println("\nWARNING: the highest ", name, " so far (", g, ") has a gap at the largest limit, ",
                                 HI, "D. To search further, use a bigger gap_max, such as gap_max=16")
    any(<=(LO), gaps) && println("\nWARNING: the highest ", name, " so far (", g, ") has a gap at the smallest limit, ", LO, "D")
end
if mode != "layouts"
    warn_edges("steady layout", keys(done))
    n > 2 && warn_edges("steady even layout", [g for g in keys(done) if allequal(split(g))])
end

# always finish by listing what was not ranked
unsteady = sort([g for (g, d) in done if !d.steady])
isempty(unsteady) || println("\nNOT STEADY, not ranked (", length(unsteady), "): ", join(unsteady, " | "))
isempty(failed) || println("\nFAILED, not ranked (", length(failed), "): ", join(sort(collect(failed)), " | "))
# end AI-written
