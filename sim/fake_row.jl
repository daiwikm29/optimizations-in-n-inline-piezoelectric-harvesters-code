# AI-written (Claude Code, 2026-12-24); reviewed by D.M. on YYYY-MM-DD
# A stand-in for row.jl with NO water and NO harvester, so the sweep code can be tested in seconds.
# The powers are made up. Never use these numbers as results.
#   gaps containing 3.5 -> a huge power, but NOT STEADY (must never win)
#   gaps containing 5.5 -> crashes (must never win)
# It also writes down the options it was given, so a test can check they arrived.
#   anything else       -> a smooth hill, highest when every gap is 4.5
harvester_at(ustar) = (; ustar)
amplitude(u) = maximum(u)
frequency(t, u) = 0.2

function run_and_save(gaps, h; runs_dir, D_cells, dt_scale, tank_height, t_max)
    mkpath(runs_dir)
    write(joinpath(runs_dir, join(gaps, "-") * ".txt"), "$D_cells $dt_scale $tank_height $t_max")
    any(==(5.5), gaps) && error("pretend crash")
    n = length(gaps) + 1
    steady = !any(==(3.5), gaps)
    total = steady ? 1 - 0.01sum(abs2, gaps .- 4.5) : 99.0
    r = (; ts = [0.0, 1.0, 2.0], us = [[0.0, 0.5, 0.1] for _ in 1:n], steady)
    q = (; powers = fill(total/n, n), total, t_start = 0.0)
    return (; folder = runs_dir, r, q)
end
# end AI-written
