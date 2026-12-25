# AI-written (Claude Code, 2026-12-24); reviewed by D.M. on YYYY-MM-DD
# A stand-in for row.jl with NO water and NO harvester, so the sweep code can be tested in seconds.
# The powers are made up. Never use these numbers as results.
#   gaps containing 3.5 -> NOT STEADY by t = 600. Usually with a huge power, but it must never win.
#                          With a 9.5 the power is tiny but still rising, and with 10 or more just tiny.
#                          By t = 1200 it is steady with a normal power, unless there is also a 2.5
#   gaps containing 5.5 -> crashes (must never win)
#   anything else       -> a smooth hill, highest when every gap is 4.5
#   10 and 10 on the finer grid -> never steady.  1.5 and 4.5 with the half step -> steady only by t = 1200
# FAKE_SLOW="4.5-4.5 1200" makes that layout steady on the finer grid only if it may run to that time.
# Setting FAKE_STEADY=1 makes every run steady, and FAKE_CRASH="4.375-4.375" crashes that layout. It also writes down the options it was given, so a
# test can check they arrived.
harvester_at(ustar) = (; ustar)
amplitude(u) = maximum(u)
frequency(t, u) = 0.2

function run_and_save(gaps, h; runs_dir, D_cells, dt_scale, tank_height, t_max)
    mkpath(runs_dir)
    write(joinpath(runs_dir, join(gaps, "-") * ".txt"), "$D_cells $dt_scale $tank_height $t_max")
    any(==(5.5), gaps) && error("pretend crash")
    get(ENV, "FAKE_CRASH", "") == join(gaps, "-") && error("pretend crash")
    n = length(gaps) + 1
    steady = !(3.5 in gaps) || (t_max >= 1200 && !(2.5 in gaps))
    gaps == [10.0, 10.0] && D_cells == 32 && (steady = false)
    gaps == [1.5, 4.5] && dt_scale == 0.5 && t_max < 1200 && (steady = false)
    haskey(ENV, "FAKE_STEADY") && (steady = true)
    slow = split(get(ENV, "FAKE_SLOW", "none 0"))
    slow[1] == join(gaps, "-") && D_cells == 32 && t_max < parse(Int, slow[2]) && (steady = false)
    change = (D_cells == 16 ? 1 : 0.98) * (dt_scale == 1 ? 1 : 0.99) * (tank_height == 16D_cells ? 1 : 0.97)
    total = steady ? change*(1 - 0.01sum(abs2, gaps .- 4.5)) : any(>=(9.5), gaps) ? 0.01 : 99.0
    if !steady   # study.jl reads these files to see the last windows of an unsteady run
        folder = mkpath(joinpath(runs_dir, "fake_row-" * join(gaps, "-") * "_M0"))
        write(joinpath(folder, "settings.csv"), "M,1\nC,0\nK,1\ntheta,1\nCp,1\nR,1\nt_min,100\n")
        for i in 1:n
            open(joinpath(folder, "harvester_$i.csv"), "w") do io
                println(io, "time,lift,displacement,velocity,voltage,power")
                for t in 0:0.5:t_max
                    swing, growth = sin(2pi*0.2t + 0.1), 9.5 in gaps ? (t/t_max)^4 : 1.0
                    println(io, join((t, 0, swing, 0, growth*sqrt(2total/n)*swing, 0), ","))
                end
            end
        end
    end
    r = (; ts = [0.0, 1.0, 2.0], us = [[0.0, 0.5, 0.1] for _ in 1:n], steady)
    q = (; powers = fill(total/n, n), total, t_start = 0.0)
    return (; folder = runs_dir, r, q)
end
# end AI-written
