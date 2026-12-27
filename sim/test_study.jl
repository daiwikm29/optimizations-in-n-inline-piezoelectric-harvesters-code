# AI-written (Claude Code, 2026-12-24); reviewed by D.M. on YYYY-MM-DD
# Tests study.jl with the made-up runs in fake_row.jl, in temporary folders. No real simulations.
# Run from the repo root:  julia +1.11.9 --project=sim sim/test_study.jl
using Test
# Stand-in rules, just to test the machinery. These are NOT D.M.'s rules. His are in study_rules.jl
const STAND_IN = joinpath(mktempdir(), "rules.jl")
write(STAND_IN, """
cutoff(best_total, error_size) = 0.9best_total
row_totals(windows) = sum(windows)
might_win(totals, cut) = totals[end] >= cut
still_rising(totals) = totals[end] > 2totals[1]
layout_error(normal, half, fine, tall, best_total) = 7normal
verdict(a, b, best_total, error_size) = a.fine === nothing ? :no_verdict : a.normal > b.normal ? :a_wins : :b_wins
""")
ENV["RULES_FILE"] = STAND_IN
ENV["ROW_FILE"] = joinpath(@__DIR__, "fake_row.jl")
include("study.jl")

function fake_sweep(dir, args...)
    cmd = `$(Base.julia_cmd()) --project=$(@__DIR__) $(joinpath(@__DIR__, "run_sweep.jl")) $(string.(args))`
    read(addenv(cmd, "ROW_FILE" => joinpath(@__DIR__, "fake_row.jl"), "RUNS_DIR" => dir), String)
end
# the old 16D setup, so most tests can stay as they were. The 56D setup has its own tests at the end
const OLD = (; tank=16, check_tank=32, move_limit=1.0, regions=3)
preview(n; kwargs...) = study(n; preview=true, OLD..., kwargs...)
quiet(f) = redirect_stdout(f, devnull)
stage(plan, name) = only(s for s in plan.stages if s.name == name)
header = "gaps,total_power,steady,seconds,finished,power,amplitude,frequency"

@testset "study" begin   # one group, so a failure in one part does not hide the others

@testset "reading results" begin
    mktempdir() do dir
        # the names study looks for must be the names the sweep really makes
        setups = ((;), (; grid=32), (; dt=0.5), (; tank=32), (; tmax=1200), (; grid=32, tank=32))
        asyncmap(setups; ntasks=3) do options
            fake_sweep(dir, "layouts", 4.752, 3, "2.0 3.0; 3.5 4.0", ["$k=$v" for (k, v) in pairs(options)]...)
        end
        for options in setups
            r = read_sweep(3, 4.752; runs_dir=dir, options...)
            @test Set(keys(r)) == Set([[2.0, 3.0], [3.5, 4.0]])
            @test r[[2.0, 3.0]].steady && r[[3.5, 4.0]].steady == haskey(options, :tmax)   # steady only by 1200
            @test sum(r[[2.0, 3.0]].power) ≈ r[[2.0, 3.0]].total
        end
        @test isempty(read_sweep(4, 4.752; runs_dir=dir))             # nothing there yet
    end
    mktempdir() do dir
        # the last line is cut off, as if the sweep were still writing it
        folder = mkpath(sweep_folder(3, 4.752; runs_dir=dir))
        write(joinpath(folder, "summary.csv"), header * "\n2.0 3.0,0.5,true,1.0,x,0.2 0.2 0.1,1 1 1,2 2 2\n4.0 4.0,0.6,true,1.0,x,0.2 0.")
        r = @test_logs (:warn,) read_sweep(3, 4.752; runs_dir=dir)
        @test collect(keys(r)) == [[2.0, 3.0]]
    end
end

@testset "preview" begin
    mktempdir() do dir
        plans = quiet(() -> [preview(n; runs_dir=dir) for n in 2:8])
        @test [p.method for p in plans] == ["map"; "map"; fill("optimizer", 5)]
        @test [p.n_left for p in plans[1:4]] == [43, 484, 10_648, 234_256]
        @test stage(plans[2], "even layouts").runs + stage(plans[2], "map of every layout").runs == 484
        @test stage(plans[3], "even layouts").runs == 22
        @test stage(plans[3], "optimizer: first grid").runs == 216 - 6     # 6 of the 216 are even layouts
        @test stage(plans[4], "optimizer: first grid").runs == 256 - 4
        small = quiet(() -> preview(3; max_runs=100, runs_dir=dir))
        @test small.method == "optimizer"
        @test stage(small, "optimizer: first grid").runs == 121 - 11
        @test quiet(() -> preview(2; max_runs=5, runs_dir=dir)).method == "optimizer"
        @test isempty(readdir(dir))                                   # the preview made nothing
        @test_throws ErrorException study(9; preview=true, runs_dir=dir)
    end
    mktempdir() do dir
        # finished layouts are not counted again
        fake_sweep(dir, "layouts", 4.752, 3, "2.0 2.0; 2.0 3.0; 3.5 4.0; 2.25 2.0")
        p = quiet(() -> preview(3; runs_dir=dir))
        @test p.n_done == 4 && p.unsteady == 1
        @test p.n_left == 481                                         # 2.25 is not on the 0.5D map
        @test stage(p, "even layouts").runs == 21
        @test stage(p, "map of every layout").runs == 460
    end
end

fake_study(dir, n; kwargs...) = quiet(() -> study(n; workers=1, check_running=false, runs_dir=dir, OLD..., kwargs...))
rows(dir, name) = [split(line, ',')[1] for line in Iterators.drop(eachline(joinpath(dir, name, "summary.csv")), 1)]

@testset "2 harvesters, no error size" begin
    mktempdir() do dir
        r = fake_study(dir, 2)
        @test !r.finished && contains(r.stopped, "no error_size")
        @test length(rows(dir, "rise_sweep_n2_U4.752")) == 42                # 43 gaps, minus the pretend crash
        @test rows(dir, "rise_sweep_n2_U4.752_tmax1200") == ["3.5"]          # the only unsteady one was rerun
        @test r.best_even.gaps == [4.5] && isempty(r.unsteady)
        @test length(r.failed) == 1 && contains(only(r.failed), "5.5")
        @test contains(read(r.file, String), "NOT FINISHED")
    end
end

@testset "3 harvesters, everything" begin
    mktempdir() do dir
        r = fake_study(dir, 3; error_size=5.0)
        main = rows(dir, "rise_sweep_n3_U4.752")
        @test allunique(main)                                                # nothing was run twice
        @test r.finished && r.error_size == 7.0                              # the bigger error size is used
        @test r.best_even.gaps == [4.5, 4.5]                                 # never the unsteady 99.0
        @test !is_even(r.best_irregular.gaps) && r.best_irregular.steady
        @test sum(r.same_length_even.gaps) ≈ sum(r.best_irregular.gaps)
        @test "4.25 4.75" in main                                            # 0.25D steps around the best
        odd = filter(g -> !all(x -> isinteger(4x), numbers(g)), main)        # only the same-length even layout
        @test all(g -> is_even(numbers(g)), odd) && length(odd) <= 2         # may be off the 0.25D grid

        # more than 10 were unsteady, so only the ones that matter were rerun
        long = rows(dir, "rise_sweep_n3_U4.752_tmax1200")
        @test "3.5 4.5" in long                                              # might win
        @test "3.5 9.5" in long                                              # still rising
        @test !("3.5 11.0" in long)                                          # tiny and flat: left out
        @test [3.5, 11.0] in [u.gaps for u in r.unsteady]                    # but listed
        # 2.5 3.5 stays unsteady and might win, so it blocks both verdicts and is named
        @test r.irregular_vs_best_even.answer == r.irregular_vs_same_length.answer == :no_verdict
        @test contains(r.irregular_vs_best_even.why, "2.5 3.5")

        @test length(r.rechecked) == 5 && !isempty(r.not_rechecked)
        @test all(x -> x in r.rechecked, (r.best_irregular, r.best_even, r.same_length_even))
        checked(end_of_name) = sort(unique(rows(dir, "rise_sweep_n3_U4.752" * end_of_name)))
        @test issubset([label(x.gaps) for x in r.rechecked if x.tmax == 600], checked("_D32"))
        @test checked("_D32") == checked("_height32D")
        @test checked("_dt0.5") == ["4.5 4.5"]

        # starting again runs nothing that is finished, and gives the same answer
        again = fake_study(dir, 3; error_size=5.0)
        @test rows(dir, "rise_sweep_n3_U4.752") == main
        @test again.best_irregular.gaps == r.best_irregular.gaps && again.finished
    end
end

@testset "measuring the error size" begin
    mktempdir() do dir
        r = fake_study(dir, 3)                                               # no error size given
        @test r.finished && r.error_size == 7.0
        kept = Dict(split(line, ',')[1] => split(line, ',') for line in eachline(error_file(dir, 16)))
        @test kept["best"][2] == "4.5 4.5"
        @test kept["close"][2] == "1.5 4.5"                                  # the highest total with a 1.5D gap
        @test rows(dir, "rise_sweep_n3_U4.752_dt0.5_tmax1200") == ["1.5 4.5"]        # unsteady, so rerun longer
        # 10 10 was picked, stayed unsteady on the finer grid even by 1200, and was swapped for the next one
        @test rows(dir, "rise_sweep_n3_U4.752_D32_tmax1200") == ["10.0 10.0"]
        @test kept["long"][2] == "10.0 10.5"
        @test only(v for (k, v) in kept if startswith(k, "skipped long"))[2] == "10.0 10.0"
        @test parse(Float64, last(kept["error_size"])) == maximum(parse(Float64, last(kept[k])) for k in ("best", "close", "long"))
        @test contains(read(r.file, String), "How the error size was measured")
        before = read(error_file(dir, 16), String)
        @test fake_study(dir, 3).finished && read(error_file(dir, 16), String) == before   # measured once, then kept
        @test fake_study(dir, 2).finished                                    # other rows read the saved one
        @test_throws ErrorException fake_study(dir, 2; fine_grid=24)         # but not for a different grid
    end
    mktempdir() do dir
        r = fake_study(dir, 3; gap_max=5.0)                                  # no long layouts to test
        @test !r.finished && contains(r.stopped, "no steady layout with every gap at least 10.0D")
        @test !isfile(error_file(dir, 16)) && r.irregular_vs_best_even.answer == :no_verdict
    end
end

# AI-written (Codex, 2026-12-26); reviewed by D.M. on YYYY-MM-DD
@testset "56D long-gap reruns precede the error checks" begin
    mktempdir() do dir
        s = (; n=3, ustar=4.752, tank=56, check_tank=112, fine_grid=32,
               gap_max=12.0, max_runs=500, runs_dir=dir, error_size=nothing)
        folder(t) = mkpath(sweep_folder(3, 4.752; tank=56, tmax=t, runs_dir=dir))
        line(g, steady) = "$(label(g)),0.6,$steady,1.0,x,0.2 0.2 0.2,1 1 1,2 2 2"
        wide = all_layouts(2, 10.0:0.5:12.0)
        open(joinpath(folder(600), "summary.csv"), "w") do io
            println(io, header)
            for g in all_layouts(2, 1.5:0.25:12.0)
                println(io, line(g, minimum(g) < 10))
            end
        end
        next(tried=Set{Any}()) = next_batch(s, look(s), tried)
        first_batch = next()
        @test first_batch.layouts == wide && first_batch.options == (; tmax=1200)
        plan = quiet(() -> preview(3; tank=56, check_tank=112, runs_dir=dir))
        @test stage(plan, "long gaps before error checks").runs == 25
        file = joinpath(folder(1200), "summary.csv")
        open(file, "w") do io
            println(io, header)
            for g in wide[1:end-1]
                println(io, line(g, false))
            end
        end
        @test next().layouts == [last(wide)]
        @test contains(next(Set([(first_batch.options, last(wide))])), "missing long-gap rerun")
        partial = read(file, String)
        write(file, partial * line(last(wide), false) * "\n")
        @test contains(next(), "no steady layout")
        @test !isfile(error_file(dir, 56))
        write(file, partial * line(last(wide), true) * "\n")
        checks = next()
        @test all(b -> startswith(b.name, "error size"), checks)
        @test count(b -> last(wide) in b.layouts && get(b.options, :tmax, 0) == 1200, checks) == 3
    end
end
# end AI-written

@testset "three different layouts for the error size" begin
    # the best layout can also be the highest one with a 1.5D gap, or the highest long one. It must not be used twice
    made_up(g, total) = (; gaps=g, total, steady=true, tmax=600)
    setups = (fine = (; grid=32), tall = (; tank=32), half = (; dt=0.5))
    rechecks = Dict((kind, tmax) => Dict{Vector{Float64},NamedTuple}() for kind in keys(setups) for tmax in (600, LONG))
    function picked(rows...)
        now = (; steady=collect(rows), best=highest(rows), setups, rechecks)
        return [c.r.gaps for c in error_tests((;), now, Set{Any}()).chosen]
    end
    others = (made_up([1.5, 6.0], 0.9), made_up([10.0, 12.0], 0.8), made_up([4.0, 4.0], 0.7))
    @test picked(made_up([1.5, 4.0], 1.0), others...) == [[1.5, 4.0], [1.5, 6.0], [10.0, 12.0]]
    @test picked(made_up([10.0, 11.0], 1.0), others...) == [[10.0, 11.0], [1.5, 6.0], [10.0, 12.0]]
    @test picked(made_up([4.0, 4.5], 1.0), others...) == [[4.0, 4.5], [1.5, 6.0], [10.0, 12.0]]
end

@testset "a verdict, and 4 harvesters" begin
    withenv("FAKE_STEADY" => "1") do
        mktempdir() do dir
            r = fake_study(dir, 3; error_size=5.0, gap_max=5.0)
            @test r.irregular_vs_best_even.answer == :b_wins                 # 4.5 4.5 is the top of the hill
            @test r.irregular_vs_same_length.answer in (:a_wins, :b_wins)
            @test contains(read(r.file, String), "even wins")
        end
        mktempdir() do dir
            # the same-length even layout crashes: study must finish, list it, and give no verdict against it
            r = withenv(() -> fake_study(dir, 3; error_size=5.0, gap_max=5.0), "FAKE_CRASH" => "4.375-4.375")
            @test r.finished && r.same_length_even === nothing
            @test r.irregular_vs_same_length.answer == :no_verdict
            @test r.irregular_vs_best_even.answer == :b_wins                 # the other comparison still works
            @test any(startswith("4.375 4.375 ("), r.failed)
        end
        mktempdir() do dir
            r = fake_study(dir, 4)                                           # the search works without an error size, but gives no verdict
            @test !r.finished && contains(r.stopped, "no error_size") && r.irregular_vs_best_even.answer == :no_verdict
            r = fake_study(dir, 4; error_size=1.0)
            @test r.finished && allunique(rows(dir, "rise_sweep_n4_U4.752"))
            @test contains(read(r.file, String), "Best found irregular")
            # layouts that crash inside the optimizer are listed, and each one only once
            @test any(endswith("(optimizer)"), r.failed) && contains(read(r.file, String), "(optimizer)")
            @test allunique(first.(split.(r.failed, " ("))) && all(contains("5.5"), r.failed)
            @test sum(r.same_length_even.gaps) ≈ sum(r.best_irregular.gaps) atol=0.001
            @test_throws ErrorException fake_study(dir, 6; error_size=1.0)   # needs the 5-harvester results
        end
        mktempdir() do dir
            r = fake_study(dir, 3; ustar=6.0, error_size=5.0, gap_max=5.0)
            @test contains(r.stopped, "not 4.752") && r.irregular_vs_best_even.answer == :no_verdict
        end
    end
end

@testset "unsteady rechecks" begin
    # 4.5 4.5 is the best layout. On the finer grid it settles only by t = 1200, or never
    for (settles, answer) in ((1200, :b_wins), (9999, :no_verdict))
        mktempdir() do dir
            r = withenv("FAKE_STEADY" => "1", "FAKE_SLOW" => "4.5-4.5 $settles") do
                fake_study(dir, 3; error_size=5.0, gap_max=5.0)
            end
            @test r.finished && r.irregular_vs_best_even.answer == answer
            @test rows(dir, "rise_sweep_n3_U4.752_D32_tmax1200") == ["4.5 4.5"]      # only the unsteady one, and once
            @test count(==("4.5 4.5"), rows(dir, "rise_sweep_n3_U4.752_D32")) == 1
            @test !isdir(joinpath(dir, "rise_sweep_n3_U4.752_height32D_tmax1200"))   # steady rechecks are not rerun
        end
    end
end

@testset "main tank height" begin
    mktempdir() do dir
        # an old 16D error size and an old 16D layout must not be used by a 56D study
        write(joinpath(mkpath(dirname(error_file(dir, 16))), "error_size.csv"), "test,percent\nfine_grid,32\nerror_size,51.84\n")
        write(joinpath(mkpath(sweep_folder(3, 4.752; runs_dir=dir)), "summary.csv"), header * "\n2.0 2.0,99.0,true,1.0,x,33 33 33,1 1 1,2 2 2\n")
        before = [read(f, String) for f in (error_file(dir, 16), joinpath(sweep_folder(3, 4.752; runs_dir=dir), "summary.csv"))]
        tall = (; tank=56, check_tank=112, gap_max=10.5)
        r = fake_study(dir, 3; tall...)
        @test r.finished && r.error_size ≈ 7.0*0.97                          # measured again, not 51.84
        @test r.best_even.gaps == [4.5, 4.5]                                 # not the 16D layout with 99
        @test before == [read(f, String) for f in (error_file(dir, 16), joinpath(sweep_folder(3, 4.752; runs_dir=dir), "summary.csv"))]
        made = filter(startswith("rise_sweep"), readdir(dir))
        @test all(d -> d == "rise_sweep_n3_U4.752" || contains(d, "_height56D") || contains(d, "_height112D"), made)
        for ending in ("_height56D", "_D32_height56D", "_dt0.5_height56D", "_height112D")
            @test "4.5 4.5" in rows(dir, "rise_sweep_n3_U4.752" * ending)
        end
        # the runs really got these settings: grid, step, tank height in cells, longest time
        got(ending) = read(joinpath(dir, "rise_sweep_n3_U4.752" * ending, "layouts", "4.5-4.5.txt"), String)
        @test got("_height56D") == "16 1.0 896 600" && got("_D32_height56D") == "32 1.0 1792 600"
        @test got("_dt0.5_height56D") == "16 0.5 896 600" && got("_height112D") == "16 1.0 1792 600"
        @test contains(r.file, "study_n3_U4.752_height56D") && contains(read(r.file, String), "112D tank")
        @test read_error(dir, 32, 56, 112) == r.error_size && read_error(dir, 32, 16, 32) == 51.84
        @test_throws ErrorException read_error(dir, 32, 56, 64)              # measured with a different taller tank
        @test quiet(() -> preview(3; runs_dir=dir, tall...)).n_done == length(rows(dir, "rise_sweep_n3_U4.752_height56D"))
    end
    mktempdir() do dir
        # a missing or wrong setting stops study before it starts anything
        for (n, wrong) in ((3, (; check_tank=nothing)), (3, (; check_tank=16)), (4, (; move_limit=nothing)), (4, (; regions=nothing)), (4, (; regions=0)), (3, (; tank=18)))
            @test_throws ErrorException fake_study(dir, n; wrong...)
        end
        @test isempty(readdir(dir))
        near(tank) = sum(s -> s.slow, quiet(() -> preview(3; runs_dir=dir, tank, check_tank=2tank)).stages)
        @test near(56) ≈ 3.5near(16)                                         # taller tanks are planned to take longer
    end
end

@testset "rules not written yet" begin
    mktempdir() do dir
        blank = joinpath(dir, "blank.jl")
        write(blank, replace(read(STAND_IN, String), r"= .*" => "= nothing"))
        code = """include($(repr(joinpath(@__DIR__, "study.jl")))); study(2; error_size=5.0, workers=1, check_running=false, tank=16, check_tank=32, runs_dir=$(repr(dir)))"""   # repr keeps the \\ in Windows paths
        out = read(addenv(`$(Base.julia_cmd()) --project=$(@__DIR__) -e $code`, "RULES_FILE" => blank), String)
        @test contains(out, "not written yet: cutoff, row_totals, might_win, still_rising, layout_error, verdict")
    end
end

end
# end AI-written
