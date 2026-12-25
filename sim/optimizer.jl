# AI-written (Claude, claude.ai, 2026-12-23); reviewed by D.M. on YYYY-MM-DD
# Finds the gaps that give the most of whatever `score` returns. Pure search: no physics here.
#
# The idea (D.M.): try big steps first, find the best region, then keep halving the step.
# Added by Claude: several starting points, a parabola guess, and never running a layout twice.
#
# `run_many` is a function you give it. It takes a list of layouts, for example
# [[5.0, 5.0], [4.0, 6.0]], and returns one score per layout, in the same order.

# every layout on a grid: all combinations of the allowed gaps
all_layouts(n_gaps, choices) = vec([collect(float.(c)) for c in Iterators.product(ntuple(_ -> choices, n_gaps)...)])

# keep a layout inside the limits and on the smallest step
snap(gaps, lo, hi, smallest) = [clamp(round(g/smallest)*smallest, lo, hi) for g in gaps]

# Three points, left/middle/right, equally spaced: how far the top of the parabola through
# them is from the middle. Returns 0 if they don't curve downward like a hill.
function parabola_shift(left, middle, right, step)
    all(isfinite, (left, middle, right)) || return 0.0   # a failed run scores -Inf
    curve = left - 2middle + right
    curve >= 0 && return 0.0
    return clamp(step*(left - right)/(2curve), -step, step)
end

"""
    optimize_gaps(run_many, n_gaps; lo=1.5, hi=12.0, big=1.0, smallest=0.25, starts=3, error_size=0.0)

1. Run every layout on a grid with the `big` step (or the layouts in `first_layouts`).
2. Take the best `starts` hills. They must be more than `big` apart in at least one gap, so
   neighbors on the grid don't count as two hills. Set `big` to the grid's step.
3. On each hill, try one step up and down in every gap, plus the parabola guess.
   Move if the score improves by more than the error size. If nothing improves, halve the step.
   The first small step is `first_step`, normally half of `big`.
   `error_size` is a percent, so in score units it is error_size/100 * the best score so far.
4. Stop when the step is below `smallest`.
Returns every layout tried with its score, and the best one.
"""
function optimize_gaps(run_many, n_gaps; lo=1.5, hi=12.0, big=1.0, smallest=0.25, starts=3,
                       error_size=0.0, first_layouts=nothing, first_step=big/2)
    seen = Dict{Vector{Float64},Float64}()
    function run_new(layouts)                      # skip anything already run
        todo = unique(filter(g -> !haskey(seen, g), layouts))
        isempty(todo) && return
        for (g, s) in zip(todo, run_many(todo)); seen[g] = s; end
    end

    coarse = first_layouts === nothing ? all_layouts(n_gaps, lo:big:hi) : first_layouts
    run_new([snap(g, lo, hi, smallest) for g in coarse])

    # the best hills: high scores that aren't right next to a better one
    order = sort(collect(keys(seen)); by = g -> -seen[g])
    hills = Vector{Float64}[]
    for g in order
        isfinite(seen[g]) || break   # Claude Code, 2026-12-24: never start from an unsteady or failed layout
        all(maximum(abs.(g .- h)) > 1.01big for h in hills) && push!(hills, g)
        length(hills) == starts && break
    end

    steps = fill(float(first_step), length(hills)); active = trues(length(hills))
    while any(active)
        # neighbours of every active hill, all in one batch so they can run in parallel
        batch = Vector{Float64}[]
        for k in findall(active), i in 1:n_gaps, sgn in (-1, 1)
            g = copy(hills[k]); g[i] += sgn*steps[k]; push!(batch, snap(g, lo, hi, smallest))
        end
        run_new(batch)
        guesses = Dict{Int,Vector{Float64}}()
        for k in findall(active)
            g = copy(hills[k]); mid = seen[hills[k]]
            for i in 1:n_gaps
                a = copy(hills[k]); a[i] -= steps[k]; b = copy(hills[k]); b[i] += steps[k]
                (a[i] < lo || b[i] > hi) && continue
                g[i] += parabola_shift(seen[snap(a, lo, hi, smallest)], mid, seen[snap(b, lo, hi, smallest)], steps[k])
            end
            guesses[k] = snap(g, lo, hi, smallest)
        end
        run_new(collect(values(guesses)))
        noise = error_size/100 * maximum(values(seen))   # Claude Code, 2026-12-24: percent -> score units
        for k in findall(active)
            near = [guesses[k]]
            for i in 1:n_gaps, sgn in (-1, 1)
                g = copy(hills[k]); g[i] += sgn*steps[k]; push!(near, snap(g, lo, hi, smallest))
            end
            best = near[argmax([seen[g] for g in near])]
            if seen[best] > seen[hills[k]] + noise
                hills[k] = best
            else
                steps[k] /= 2
                steps[k] < smallest && (active[k] = false)
            end
        end
    end
    best = argmax(seen)
    return (; best, score = seen[best], tried = seen, hills)
end
# end AI-written
