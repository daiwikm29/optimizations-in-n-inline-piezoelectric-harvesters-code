# AI-written (Claude Code, 2026-12-24); reviewed by D.M. on YYYY-MM-DD
# Tests run_sweep.jl with the made-up runs in fake_row.jl. Everything goes in a temporary folder,
# never in runs/. Run from the repo root:
#   julia +1.11.9 --project=sim sim/test_run_sweep.jl
using Test, DelimitedFiles
const SWEEP = joinpath(@__DIR__, "run_sweep.jl")

# run the sweep with fake runs and return everything it printed
function fake_sweep(dir, args...)
    cmd = `$(Base.julia_cmd()) --project=$(@__DIR__) $SWEEP $(string.(args))`
    read(addenv(cmd, "ROW_FILE" => joinpath(@__DIR__, "fake_row.jl"), "RUNS_DIR" => dir), String)
end
best_line(out) = only(filter(startswith("Best steady layout"), split(out, '\n')))
fails(dir, args...) = try fake_sweep(dir, args...); false catch; true end
gaps_in(dir, name) = readdlm(joinpath(dir, name, "summary.csv"), ',', String; skipstart=1)[:, 1]
nrows(dir, name) = countlines(joinpath(dir, name, "summary.csv")) - 1

@testset "a cut-off summary.csv stops the sweep" begin
    row = "4.5 4.5,0.9925,true,412.3,2026-12-24T22:53:26.912,0.33 0.33 0.33,0.5 0.5 0.5,0.2 0.2 0.2"
    head = "gaps,total_power,steady,seconds,finished,power,amplitude,frequency\n4.0 4.0,0.5,true,1.0,x,1 1 1,1 1 1,1 1 1\n"
    # cut inside the gaps, the total, the word true, a later column and the last number, and just before the new line
    results = asyncmap((2, 11, 17, 40, length(row) - 1, length(row)); ntasks=3) do cut
        mktempdir() do dir
            file = joinpath(mkpath(joinpath(dir, "rise_sweep_n3_U4.0")), "summary.csv")
            write(file, head * row[1:cut])
            stopped = fails(dir, "layouts", 4.0, 3, "2.0 2.0")
            (stopped, read(file, String) == head * row[1:cut])   # and the file was left alone
        end
    end
    for (stopped, untouched) in results; @test stopped; @test untouched; end
    mktempdir() do dir                                           # a damaged line in the middle is caught too
        file = joinpath(mkpath(joinpath(dir, "rise_sweep_n3_U4.0")), "summary.csv")
        write(file, head * "4.5 4.5,0.92.0 2.0,0.8,true,1.0,x,1 1 1,1 1 1,1 1 1\n" * row * "\n")
        @test fails(dir, "layouts", 4.0, 3, "2.0 2.0")
        write(file, replace(head * row * "\n", "\n" => "\r\n"))   # whole lines with Windows line endings are fine
        @test occursin("2 layouts already finished", fake_sweep(dir, "layouts", 4.0, 3, "2.0 2.0"))
    end
end

@testset "unsteady and failed runs are never ranked" begin
    mktempdir() do dir
        # new runs: 3.5 has the biggest power but is unsteady, 5.5 crashes
        out = fake_sweep(dir, "optimize", 4.0, 3, 0.0)
        @test occursin("[4.5, 4.5]", best_line(out))
        @test occursin("NOT STEADY, not ranked (", out)
        @test occursin("FAILED, not ranked (", out)

        # start again: everything loads from summary.csv, and the answer must not change
        before = nrows(dir, "rise_sweep_n3_U4.0")
        again = fake_sweep(dir, "optimize", 4.0, 3, 0.0)
        @test best_line(again) == best_line(out)
        @test nrows(dir, "rise_sweep_n3_U4.0") == before     # no finished layout was run twice
    end
    mktempdir() do dir
        # an old summary.csv written before this change, where the unsteady row has the most power
        old = mkpath(joinpath(dir, "rise_sweep_n2_U4.0"))
        write(joinpath(old, "summary.csv"), """
        gaps,total_power,steady,seconds,finished,power,amplitude,frequency
        2.5,50.0,false,1.0,2026-12-24T00:00:00,25.0 25.0,0.5 0.5,0.2 0.2
        4.5,1.0,true,1.0,2026-12-24T00:00:00,0.5 0.5,0.5 0.5,0.2 0.2
        """)
        out = fake_sweep(dir, "optimize", 4.0, 2, 0.0)
        @test occursin("2 layouts already finished, skipping them (1 of them not steady", out)
        @test occursin("[4.5]", best_line(out))
    end
    mktempdir() do dir
        # 6 harvesters start from the best 5-harvester rows: an unsteady one must not be used
        old = mkpath(joinpath(dir, "rise_sweep_n5_U4.0"))
        write(joinpath(old, "summary.csv"), """
        gaps,total_power,steady,seconds,finished,power,amplitude,frequency
        7.25 7.25 7.25 7.25,50.0,false,1.0,2026-12-24T00:00:00,1,1,1
        4.5 4.5 4.5 4.0,1.0,true,1.0,2026-12-24T00:00:00,1,1,1
        """)
        out = fake_sweep(dir, "optimize", 4.0, 6, 0.0)
        tried = readdlm(joinpath(dir, "rise_sweep_n6_U4.0", "summary.csv"), ',', String; skipstart=1)[:, 1]
        @test !any(contains("7.25 7.25 7.25 7.25"), tried)
        @test any(startswith("4.5 4.5 4.5 4.0"), tried)
        @test occursin("[4.5, 4.5, 4.5, 4.5, 4.5]", best_line(out))
    end
    mktempdir() do dir
        # nothing steady at all: it must say so instead of naming a best
        old = mkpath(joinpath(dir, "rise_sweep_n2_U4.0"))
        rows = ["$g,50.0,false,1.0,x,1,1,1" for g in 1.5:0.25:12.0]
        write(joinpath(old, "summary.csv"), join(["gaps,total_power,steady,seconds,finished,power,amplitude,frequency"; rows], "\n") * "\n")
        out = fake_sweep(dir, "optimize", 4.0, 2, 0.0)
        @test occursin("No best layout", out)
        @test !occursin("Best steady layout", out)
    end
end

@testset "regular mode" begin
    mktempdir() do dir
        # 4.5 4.5 is already finished (with an odd total, so we can tell if it was run again)
        old = mkpath(joinpath(dir, "rise_sweep_n3_U4.0"))
        write(joinpath(old, "summary.csv"), """
        gaps,total_power,steady,seconds,finished,power,amplitude,frequency
        4.5 4.5,0.123,true,1.0,x,1,1,1
        2.0 3.0,0.5,true,1.0,x,1,1,1
        """)
        fake_sweep(dir, "regular", 4.0, 3)
        gaps = gaps_in(dir, "rise_sweep_n3_U4.0")
        want = ["$g $g" for g in 1.5:0.5:12.0 if g != 5.5]     # 5.5 is the pretend crash
        @test length(want) == 21
        @test sort(gaps) == sort([want; "2.0 3.0"])             # equal gaps only, none run twice
        @test occursin("4.5 4.5,0.123", read(joinpath(old, "summary.csv"), String))
    end
end

@testset "12D limit and first grids" begin
    header = "gaps,total_power,steady,seconds,finished,power,amplitude,frequency"
    mktempdir() do dir
        # power that keeps rising with the gap: the best is at the limit, so it must warn
        old = mkpath(joinpath(dir, "rise_sweep_n2_U4.0"))
        write(joinpath(old, "summary.csv"), join([header; ["$g,$g,true,1.0,x,1,1,1" for g in 1.5:0.25:12.0]], "\n") * "\n")
        out = fake_sweep(dir, "optimize", 4.0, 2, 0.0)
        @test occursin("[12.0]", best_line(out))
        @test occursin("(12.0) has a gap at the largest limit, 12.0D", out)
    end
    mktempdir() do dir
        out = fake_sweep(dir, "map", 4.0, 2, 0.5)
        @test nrows(dir, "rise_sweep_n2_U4.0") == 21            # 22 gaps up to 12D, minus the pretend crash
        @test !occursin("WARNING", out)                         # the best is 4.5, not on a limit
    end
    for (n, first_grid) in ((4, 1.5:2.0:11.5), (5, 2.0:3.0:11.0))
        mktempdir() do dir
            fake_sweep(dir, "optimize", 4.0, n, 0.0)
            tried = Set(gaps_in(dir, "rise_sweep_n$(n)_U4.0"))
            ok = filter(g -> !(5.5 in g), vec(collect(Iterators.product(ntuple(_ -> first_grid, n - 1)...))))
            @test all(join(g, " ") in tried for g in ok)
        end
    end
end

@testset "regions option" begin
    mktempdir() do dir
        out = fake_sweep(dir, "optimize", 4.0, 3, 0.5, "regions=8", "tank=56")
        @test occursin("Refining up to 8 regions, moving only for a gain above 0.5%", out)
        @test isdir(joinpath(dir, "rise_sweep_n3_U4.0_height56D"))
        hills = eval(Meta.parse(split(only(filter(startswith("Other good hills"), split(out, '\n'))), ": ")[2]))
        @test 3 < length(hills) <= 8
        @test fails(dir, "optimize", 4.0, 3, 0.5, "regions=0")
    end
end

@testset "4 harvesters: 1D map, or back to the 2D grid" begin
    layouts = vec([[a, b, c] for a in 1.5:1.0:11.5, b in 1.5:1.0:11.5, c in 1.5:1.0:11.5])
    # seven hills on the map. The one at 8.5 9.5 1.5 is unsteady with the most power, so it must never be used
    tops = [[4.5, 4.5, 4.5], [1.5, 9.5, 9.5], [9.5, 1.5, 9.5], [9.5, 9.5, 9.5], [1.5, 1.5, 9.5], [9.5, 1.5, 1.5]]
    power(g) = g == [8.5, 9.5, 1.5] ? 99.0 : 0.01 + maximum((0.95 - 0.02k) * exp(-sum(abs2, g .- t)) for (k, t) in enumerate(tops))
    row(g) = join((join(g, " "), power(g), g != [8.5, 9.5, 1.5], 1.0, "x", "1 1 1 1", "1 1 1 1", "1 1 1 1"), ",")
    on_2D(g) = all(x -> isinteger((x - 1.5)/2), g)
    function start_from(rows)
        mktempdir() do dir
            file = joinpath(mkpath(joinpath(dir, "rise_sweep_n4_U4.0")), "summary.csv")
            write(file, "gaps,total_power,steady,seconds,finished,power,amplitude,frequency\n" * join(row.(rows), "\n") * "\n")
            out = withenv(() -> fake_sweep(dir, "optimize", 4.0, 4, 1.0), "FAKE_STEADY" => "1")
            hills = eval(Meta.parse(split(only(filter(startswith("Other good hills"), split(out, '\n'))), ": ")[2]))
            return out, hills, nrows(dir, "rise_sweep_n4_U4.0") - length(rows)
        end
    end
    full, partial = asyncmap(start_from, (layouts, filter(g -> on_2D(g) || g[3] < 6, layouts)))
    @test occursin("1D map is finished (0 missing)", full[1])
    @test length(full[2]) == 5 && !any(h -> maximum(abs.(h .- [8.5, 9.5, 1.5])) < 0.1, full[2])
    @test 0 < full[3] < 200                                    # only small moves were new. The map was reused
    @test occursin("1D map is not finished", partial[1])
    @test length(partial[2]) == 3                              # the 2D plan is unchanged
    println("extra runs: ", full[3], " after the full map, ", partial[3], " after the 2D grid")
end

@testset "options and separate folders" begin
    mktempdir() do dir
        settings(name, g) = read(joinpath(dir, name, "layouts", "$g.txt"), String)
        fake_sweep(dir, "layouts", 4.0, 3, "2.0 3.0; 4.0 4.0")
        @test sort(gaps_in(dir, "rise_sweep_n3_U4.0")) == ["2.0 3.0", "4.0 4.0"]
        @test settings("rise_sweep_n3_U4.0", "2.0-3.0") == "16 1.0 256 600"
        for (option, name, want) in (("grid=32", "_D32", "32 1.0 512 600"), ("dt=0.5", "_dt0.5", "16 0.5 256 600"),
                                     ("tank=32", "_height32D", "16 1.0 512 600"), ("tmax=1200", "_tmax1200", "16 1.0 256 1200"))
            fake_sweep(dir, "layouts", 4.0, 3, "2.0 3.0", option)
            @test settings("rise_sweep_n3_U4.0" * name, "2.0-3.0") == want
        end
        fake_sweep(dir, "layouts", 4.0, 3, "2.0 3.0", "tank=32", "grid=32")
        @test settings("rise_sweep_n3_U4.0_D32_height32D", "2.0-3.0") == "32 1.0 1024 600"
        @test nrows(dir, "rise_sweep_n3_U4.0") == 2             # the normal folder was not touched
        # mistakes stop before anything runs
        n_folders = length(readdir(dir))
        @test fails(dir, "layouts", 4.0, 3, "2.0")
        @test fails(dir, "layouts", 4.0, 3, "1.0 2.0")
        @test fails(dir, "map", 4.0, 3, 1.0, "gird=32")
        @test fails(dir, "map", 4.0, 3, 1.0, "grid=20")
        @test fails(dir, "mpa", 4.0, 3, 1.0)
        @test length(readdir(dir)) == n_folders
    end
end
# end AI-written
