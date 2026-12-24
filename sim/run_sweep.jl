# AI-written (Claude, claude.ai, 2026-12-23); reviewed by D.M. on YYYY-MM-DD
# Runs many layouts at once, saves each one as it finishes, and never repeats a finished one.
# If it stops halfway, start it again with the same command and it carries on.
#
# It needs ONE function, written by D.M. in sim/row.jl:
#     run_row(gaps; ustar) -> (; power, amplitude, frequency, steady)
# where power, amplitude and frequency have one number per harvester (front to back),
# and steady is true if the averages had stopped changing.
#
# From the repo root, using 4 processor cores:
#   julia +1.11.9 -p 4 --project=sim sim/run_sweep.jl map      <ustar> <harvesters> <step>
#   julia +1.11.9 -p 4 --project=sim sim/run_sweep.jl optimize <ustar> <harvesters> <noise>
# <noise> is how much better a layout must be to count as better. D.M. sets it from his own
# grid and time-step checks, in the same units as total power.
using Distributed, DelimitedFiles, Dates
const HERE = @__DIR__
include(joinpath(HERE, "optimizer.jl"))
const ROW_FILE = get(ENV, "ROW_FILE", joinpath(HERE, "row.jl"))
@everywhere include($ROW_FILE)

length(ARGS) >= 3 || error("usage: run_sweep.jl map|optimize <ustar> <harvesters> [step or noise]")
mode, ustar, n = ARGS[1], parse(Float64, ARGS[2]), parse(Int, ARGS[3])
extra = length(ARGS) >= 4 ? parse(Float64, ARGS[4]) : (mode == "map" ? 1.0 : 0.0)
const LO, HI = 1.5, 8.0   # smallest and largest gap, center to center, in diameters
folder = joinpath(get(ENV, "RUNS_DIR", "runs"), "rise_sweep_n$(n)_U$(ustar)")
mkpath(folder)
file = joinpath(folder, "summary.csv")

key(g) = join(g, " ")
done = Dict{String,Float64}()
if isfile(file) && countlines(file) > 1
    rows = readdlm(file, ',', String; skipstart=1)
    for i in 1:size(rows, 1); done[rows[i, 1]] = parse(Float64, rows[i, 2]); end
    println(length(done), " layouts already finished, skipping them")
else
    open(file, "w") do io
        println(io, "gaps,total_power,steady,seconds,finished,power,amplitude,frequency")
    end
end

# run a list of layouts in parallel; return the total power of each
function run_many(layouts)
    todo = filter(g -> !haskey(done, key(g)), layouts)
    results = RemoteChannel(() -> Channel{Any}(length(todo) + 1))
    saver = @async for _ in 1:length(todo)
        g, r, sec = take!(results)
        if r isa Exception
            println("FAILED ", key(g), ": ", sprint(showerror, r)); continue
        end
        total = sum(r.power)
        open(file, "a") do io
            println(io, join([key(g), total, r.steady, round(sec, digits=1), now(),
                              join(r.power, " "), join(r.amplitude, " "), join(r.frequency, " ")], ","))
        end
        done[key(g)] = total
        println(rpad(key(g), 28), "total ", round(total, sigdigits=4), r.steady ? "" : "   NOT STEADY")
    end
    pmap(todo) do g
        t = time()
        r = try run_row(g; ustar) catch e; e end
        put!(results, (g, r, time() - t)); nothing
    end
    wait(saver)
    return [get(done, key(g), -Inf) for g in layouts]
end

if mode == "map"
    run_many(all_layouts(n - 1, LO:extra:HI))
else
    # 5 harvesters: a 1D grid is too many runs, so start from a coarser one
    # 6 or more: even that is too many, so start from every even layout, plus the best layouts of
    # the row one shorter with one gap added at the back or front (run the shorter row first)
    first = nothing
    if n == 5
        first = all_layouts(n - 1, [2.0, 4.5, 7.0])
    elseif n >= 6
        shorter = joinpath(dirname(folder), "rise_sweep_n$(n-1)_U$(ustar)", "summary.csv")
        (isfile(shorter) && countlines(shorter) > 1) || error("run the optimizer for $(n-1) harvesters at this ustar first")
        rows = readdlm(shorter, ',', String; skipstart=1)
        top = sortperm(parse.(Float64, rows[:, 2]); rev=true)[1:min(3, end)]
        first = [fill(g, n - 1) for g in LO:0.5:HI]
        for i in top, g in LO:1.0:HI
            old = parse.(Float64, split(rows[i, 1]))
            push!(first, [old; g], [g; old])
        end
    end
    r = optimize_gaps(run_many, n - 1; lo=LO, hi=HI, noise=extra, first_layouts=first)
    println("\nBest layout found: ", r.best, "   total ", r.score, "   layouts run: ", length(r.tried))
    println("Other good hills: ", r.hills)
end
# end AI-written
