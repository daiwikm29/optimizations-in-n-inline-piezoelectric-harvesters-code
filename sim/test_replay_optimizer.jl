# AI-written (Claude Code, 2026-12-27); reviewed by D.M. on YYYY-MM-DD
# Tests replay_optimizer.jl on made-up maps where the answer is known. No water and no saved results.
#   julia +1.11.9 --project=sim sim/test_replay_optimizer.jl
using Test
include("replay_optimizer.jl")
make_map(f, n, step) = Dict(g => float(f(g)) for g in all_layouts(n - 1, 1.5:step:12.0))

@testset "replay" begin
    # one smooth hill: every climb and every search must reach the top
    for (n, step) in ((2, 0.25), (3, 0.5))
        r = replay(make_map(g -> 100 - sum(abs2, g .- 4.5), n, step), n)
        @test r.top == fill(4.5, n - 1)
        @test length(r.climbs) == length(all_layouts(n - 1, 1.5:step:12.0))
        @test all(c -> c.finish == r.top, r.climbs)
        @test all(s -> s.best == r.top, r.searches)
        @test length(r.searches) == (n == 2 ? 24 : 12)
    end
    # two hills: 4.0 (lower) and 10.0 (highest). Climbs split between them, the full search finds the highest
    r = replay(make_map(g -> max(50 - (g[1] - 4)^2, 60 - (g[1] - 10)^2), 2, 0.25), 2)
    @test r.top == [10.0]
    @test Set(c.finish for c in r.climbs) == Set([[4.0], [10.0]])
    @test all(c -> c.start[1] > 3 || c.finish == [4.0], r.climbs)
    @test r.below([4.0]) ≈ 100*(1 - 50/60)
    @test all(s -> s.best == [10.0], r.searches)
    # unsteady layouts are never a start, an end or the highest
    hill = make_map(g -> 100 - sum(abs2, g .- 4.5), 3, 0.5)
    hill[[4.5, 4.5]] = -Inf
    r = replay(hill, 3)
    @test r.top != [4.5, 4.5] && length(r.steady) == 483
    @test all(c -> c.start != [4.5, 4.5] && c.finish != [4.5, 4.5], r.climbs)
    # an unfinished map is refused, up to 1% missing is allowed
    holes = copy(hill)
    for k in 1:4; delete!(holes, [12.0, 1.0 + k/2]); end
    @test length(replay(holes, 3).missing_) == 4
    delete!(holes, [12.0, 3.5])
    @test_throws ErrorException replay(holes, 3)
    # reading and saving files
    mktempdir() do dir
        file = joinpath(dir, "summary.csv")
        write(file, "header\n2.0 3.0,0.5,true,1,x,a,b,c\n2.0 3.5,9.0,false,1,x,a,b,c\n")
        @test saved_scores(file) == Dict([2.0, 3.0] => 0.5, [2.0, 3.5] => -Inf)
        save_replay(r, joinpath(dir, "out"))
        @test countlines(joinpath(dir, "out", "climbs.csv")) == 484
        @test countlines(joinpath(dir, "out", "searches.csv")) == 13
    end
end

@testset "replay without a full map" begin
    quarter(n, f) = Dict(g => float(f(g)) for g in all_layouts(n - 1, 1.5:0.25:12.0))
    grid = (; big=2.0, first_gap=1.5)
    # two hills, 3.5 (highest) and 9.5. With every layout there, nothing is unknown
    f(g) = max(60 - sum(abs2, g .- 3.5), 50 - sum(abs2, g .- 9.5))
    full = quarter(3, f)
    r = replay_unfinished(full, 3; grid)
    @test r.top == r.best == [3.5, 3.5]
    @test all(c -> c.finish !== nothing, r.climbs) && Set(c.finish for c in r.climbs) == Set([[3.5, 3.5], [9.5, 9.5]])
    @test length(r.starts) == length(r.ends) == REGIONS && r.starts[1] == [3.5, 3.5]
    @test all(a -> all(x -> isinteger((x - 1.5)/2), a), r.starts)      # every start is on the first grid
    # it does exactly what the optimizer does
    again = optimize_gaps(gs -> [full[g] for g in gs], 2; error_size=MOVE_LIMIT, first_layouts=all_layouts(2, 1.5:2.0:12.0), big=2.0, first_step=1.0, starts=REGIONS)
    @test again.hills == r.ends && again.best == r.best && length(again.tried) == r.used
    # keep only what the real search ran: the search is the same, and a climb is either the same or unknown
    part = Dict(g => full[g] for g in keys(again.tried))
    p = replay_unfinished(part, 3; grid)
    @test p.ends == r.ends && p.used == length(part)
    truth = Dict(c.start => c.finish for c in r.climbs)
    @test all(c -> c.finish === nothing || c.finish == truth[c.start], p.climbs)
    @test 0 < count(c -> c.finish === nothing, p.climbs) < length(p.climbs)
    # a layout the real search needs is missing: stop, don't guess
    hole = copy(part); delete!(hole, [3.25, 3.5])
    @test_throws NeverRun replay_unfinished(hole, 3; grid)
    # unsteady layouts and layouts off the 0.25D grid are never starts
    full[[3.5, 3.5]] = -Inf; full[[1.9167, 1.9167]] = 99.0
    u = replay_unfinished(full, 3; grid)
    @test u.top != [3.5, 3.5] && all(c -> !(c.start in ([3.5, 3.5], [1.9167, 1.9167])) && c.finish != [3.5, 3.5], u.climbs)
    # the grids run_sweep.jl uses
    @test length(all_layouts(3, real_grid(4).first_gap:real_grid(4).big:12.0)) == 216
    @test length(all_layouts(4, real_grid(5).first_gap:real_grid(5).big:12.0)) == 256
    mktempdir() do dir
        save_unfinished(p, dir)
        @test countlines(joinpath(dir, "climbs.csv")) == length(p.climbs) + 1
        @test count(contains("can't tell"), readlines(joinpath(dir, "climbs.csv"))) == count(c -> c.finish === nothing, p.climbs)
        @test countlines(joinpath(dir, "regions.csv")) == REGIONS + 1
    end
end
# end AI-written
