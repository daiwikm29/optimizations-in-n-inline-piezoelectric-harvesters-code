# AI-written (Claude Code, 2026-12-24); reviewed by D.M. on YYYY-MM-DD
# Plots 2 or 3 finished layouts of the same sweep on top of each other, to see why they differ.
# It only reads saved files and never starts a simulation. From the repo root:
#   julia +1.11.9 --project=sim sim/plot_layouts.jl final_runs/rise_sweep_n3_U4.752 "1.5 7.5" "1.5 8.0"
# Left:  power of each harvester, averaged over one swing at a time, for the whole run.
# Right: the last few swings that every run has. Time 0 is when that run's FRONT harvester passes the
#        middle going up, so you can compare the timing of the harvesters behind it.
# The picture goes in the sweep's own plots/ folder.
using Plots, DelimitedFiles
include("harvester.jl")   # for D.M.'s time_average

const SWINGS_SHOWN = 4
const COLORS = ["#257de0", "#f47230", "#00b894"]   # still tell apart with common color blindness
const INK, GRAY = "#191919", "#666666"

function load_layout(sweep, gaps)
    layouts = joinpath(sweep, "layouts")
    tag = "_row-" * join(split(gaps), "-") * "_M"
    found = filter(contains(tag), readdir(layouts))
    length(found) == 1 || error("expected one folder for gaps $gaps, found $(length(found))")
    dir = joinpath(layouts, found[1])
    s = readdlm(joinpath(dir, "summary.csv"), ',')
    steady = string(only(s[s[:, 1] .== "steady", 2])) == "true"
    n = length(split(gaps)) + 1
    data = [readdlm(joinpath(dir, "harvester_$i.csv"), ','; skipstart=1) for i in 1:n]
    return (; gaps, steady, n, t = Float64.(data[1][:, 1]),
              u = [Float64.(d[:, 3]) for d in data], P = [Float64.(d[:, 6]) for d in data])
end

# rows where a harvester passes the middle going up
up_crossings(u) = [j for j in 2:length(u) if u[j-1] < 0 <= u[j]]

# average power over each whole swing, and the middle time of that swing
function swing_power(t, u, P)
    ups = up_crossings(u)
    pairs = zip(ups[1:end-1], ups[2:end])
    return [(t[a] + t[b])/2 for (a, b) in pairs], [time_average(t[a:b], P[a:b]) for (a, b) in pairs]
end

length(ARGS) in (3, 4) || error("usage: plot_layouts.jl <sweep folder> \"<gaps>\" \"<gaps>\" [\"<gaps>\"]")
sweep = ARGS[1]
runs = [load_layout(sweep, g) for g in ARGS[2:end]]
n = runs[1].n
all(r.n == n for r in runs) || error("the layouts must have the same number of harvesters")

swings = [[swing_power(r.t, r.u[i], r.P[i]) for i in 1:n] for r in runs]
top_power = 1.08maximum(maximum(p) for s in swings for (_, p) in s)
t_end = minimum(r.t[end] for r in runs)                   # the last time every run has
# in each run, the front harvester's upward crossing that leaves SWINGS_SHOWN swings before t_end
starts = map(runs) do r
    ups = filter(j -> r.t[j] <= t_end, up_crossings(r.u[1]))
    r.t[ups[end-SWINGS_SHOWN]]
end
shown = minimum(begin
    ups = filter(j -> r.t[j] <= t_end, up_crossings(r.u[1]))
    r.t[ups[end]] - t0 end for (r, t0) in zip(runs, starts))
top_u = 1.08maximum(maximum(abs, r.u[i][t0 .<= r.t .<= t0 + shown]) for (r, t0) in zip(runs, starts) for i in 1:n)

style = (; framestyle=:axes, grid=true, gridalpha=1, foreground_color_grid="#e8e8e8", gridlinewidth=1,
           foreground_color_axis=GRAY, foreground_color_text=GRAY, tickfontsize=8, guidefontsize=9,
           titlefontsize=10, titlelocation=:left, titlefontcolor=INK, guidefontcolor=GRAY,
           legendfontsize=9, legendfontcolor=INK, foreground_color_legend=nothing, background_color_legend=:white)
panels = []
for i in 1:n
    place = i == 1 ? "Front harvester" : i == n ? "Back harvester" : "Harvester $i"
    left = plot(; title="$place: power, one swing at a time", ylabel="average power", ylims=(0, top_power), xlims=(0, maximum(r.t[end] for r in runs)),
                  xlabel = i == n ? "time" : "", legend = i == 1 ? :bottomright : false, style...)
    right = plot(; title="$place: swing", ylabel="position (diameters)", ylims=(-top_u, top_u), xlims=(0, shown),
                   xlabel = i == n ? "time since the front harvester passed the middle, going up" : "", legend=false, style...)
    for (k, r) in enumerate(runs)
        name = "gaps " * join(split(r.gaps), " and ") * (r.steady ? "" : " (NOT STEADY)")
        plot!(left, swings[k][i]...; color=COLORS[k], lw=2, label=name)
        w = findall(starts[k] .<= r.t .<= starts[k] + shown)
        plot!(right, r.t[w] .- starts[k], r.u[i][w]; color=COLORS[k], lw=2, label="")
    end
    push!(panels, left, right)
end
fig = plot(panels...; layout=(n, 2), size=(1200, 270n), dpi=150, left_margin=6Plots.mm, bottom_margin=5Plots.mm, top_margin=4Plots.mm)
out = joinpath(mkpath(joinpath(sweep, "plots")), join([join(split(r.gaps), "-") for r in runs], "_vs_") * ".png")
savefig(fig, out)
println("Saved ", out)

println("Swings shown on the right start at t = ", join(round.(starts, digits=1), " and "), " and last ", round(shown, digits=1))
# end AI-written
