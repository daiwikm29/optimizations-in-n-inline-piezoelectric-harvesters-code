# AI-written (Claude, claude.ai, 2026-12-23); reviewed by D.M. on YYYY-MM-DD
# Tests the search on made-up functions where the best answer is known. No water, no harvester.
# Run from the repo root:  julia +1.11.9 sim/test_optimizer.jl
using Test
include("optimizer.jl")
batch(f) = layouts -> [f(g) for g in layouts]
truth(f, n; step=0.25) = maximum(f(g) for g in all_layouts(n, 3.0:step:8.0))

one_hill(g)  = 10 - sum(abs2, g .- (4.3 .+ 0.4 .* (1:length(g))))       # one smooth hill
wavy(g)      = sum(cos.(2pi .* g ./ 4.6)) + 0.3cos(2pi*sum(g)/4.6) - 0.02sum(g)   # repeats, several hills
edge(g)      = sum(g)                                                    # best is on the limit

@testset "optimizer" begin
    @test parabola_shift(0.0, 1.0, 0.0, 1.0) == 0          # symmetric hill: stay
    @test parabola_shift(-(1.3^2), -(0.3^2), -(0.7^2), 1.0) ≈ 0.3   # top of the hill is 0.3 to the right
    for (name, f) in (("one hill", one_hill), ("wavy", wavy), ("edge", edge)), n in 1:4
        r = optimize_gaps(batch(f), n; lo=3.0, first_layouts = n == 4 ? all_layouts(4, 3.0:2.5:8.0) : nothing)
        full = 21^n
        println(rpad(name, 10), "gaps ", n, "   best ", r.best, "   runs ", length(r.tried), " of ", full)
        @test r.score >= truth(f, n) - 0.02*abs(truth(f, n))
    end
    # a layout that failed to run must not break the search
    broken(g) = g == [5.0, 5.0] ? -Inf : one_hill(g)
    @test all(isfinite, optimize_gaps(batch(broken), 2; lo=3.0).best)
    # the error size is a percent of the best score (Claude Code, 2026-12-24). Around the start, 3.0,
    # the best step up is from 100 to 104: worth moving for at 3 percent, not at 5 percent
    small_step(g) = g[1] >= 3.5 ? 104.0 : 100.0
    moved(p) = optimize_gaps(batch(small_step), 1; lo=3.0, first_layouts=[[3.0]], error_size=p).hills[1] != [3.0]
    @test moved(3.0) && !moved(5.0)
    calls = Ref(0); optimize_gaps(l -> (calls[] += length(l); [one_hill(g) for g in l]), 2; lo=3.0)
    @test calls[] == length(optimize_gaps(batch(one_hill), 2; lo=3.0).tried)     # nothing is run twice
end
# end AI-written
