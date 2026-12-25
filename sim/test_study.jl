# AI-written (Claude Code, 2026-12-24); reviewed by D.M. on YYYY-MM-DD
# Tests study.jl with the made-up runs in fake_row.jl, in temporary folders. No real simulations.
# Run from the repo root:  julia +1.11.9 --project=sim sim/test_study.jl
using Test
include("study.jl")

function fake_sweep(dir, args...)
    cmd = `$(Base.julia_cmd()) --project=$(@__DIR__) $(joinpath(@__DIR__, "run_sweep.jl")) $(string.(args))`
    read(addenv(cmd, "ROW_FILE" => joinpath(@__DIR__, "fake_row.jl"), "RUNS_DIR" => dir), String)
end
quiet(f) = redirect_stdout(f, devnull)
stage(plan, name) = only(s for s in plan.stages if s.name == name)
header = "gaps,total_power,steady,seconds,finished,power,amplitude,frequency"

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
            @test r[[2.0, 3.0]].steady && !r[[3.5, 4.0]].steady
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
        plans = quiet(() -> [study(n; preview=true, runs_dir=dir) for n in 2:8])
        @test [p.method for p in plans] == ["map"; "map"; fill("optimizer", 5)]
        @test [p.n_left for p in plans[1:4]] == [43, 484, 10_648, 234_256]
        @test stage(plans[2], "even layouts").runs + stage(plans[2], "map of every layout").runs == 484
        @test stage(plans[3], "even layouts").runs == 22
        @test stage(plans[3], "optimizer: first grid").runs == 216 - 6     # 6 of the 216 are even layouts
        @test stage(plans[4], "optimizer: first grid").runs == 256 - 4
        small = quiet(() -> study(3; preview=true, max_runs=100, runs_dir=dir))
        @test small.method == "optimizer"
        @test stage(small, "optimizer: first grid").runs == 121 - 11
        @test quiet(() -> study(2; preview=true, max_runs=5, runs_dir=dir)).method == "optimizer"
        @test isempty(readdir(dir))                                   # the preview made nothing
        @test_throws ErrorException study(3; runs_dir=dir)            # it can't start runs yet
        @test_throws ErrorException study(9; preview=true, runs_dir=dir)
    end
    mktempdir() do dir
        # finished layouts are not counted again
        fake_sweep(dir, "layouts", 4.752, 3, "2.0 2.0; 2.0 3.0; 3.5 4.0; 2.25 2.0")
        p = quiet(() -> study(3; preview=true, runs_dir=dir))
        @test p.n_done == 4 && p.unsteady == 1
        @test p.n_left == 481                                         # 2.25 is not on the 0.5D map
        @test stage(p, "even layouts").runs == 21
        @test stage(p, "map of every layout").runs == 460
    end
end
# end AI-written
