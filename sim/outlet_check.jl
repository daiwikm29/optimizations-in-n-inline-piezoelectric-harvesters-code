# AI-written (Claude Code, 2026-12-29); reviewed by D.M. on YYYY-MM-DD
# Glue only: reruns six layouts with a longer tank, so the outlet is at least 32D behind the last harvester.
# Everything else is the normal setup: 16 cells per diameter, 56D tank height, normal time step, U* = 4.752.
# It calls D.M.'s run_and_save. It changes no old files and doesn't judge the results.
#
# From the repo root:
#   caffeinate -i julia +1.11.9 -p 4 --project=sim sim/outlet_check.jl
# If it stops halfway, use the same command again: finished runs are read back, not repeated.
using Distributed, DelimitedFiles
const ROW_FILE = get(ENV, "ROW_FILE", joinpath(@__DIR__, "row.jl"))
const OUT = abspath(get(ENV, "OUT_DIR", joinpath(@__DIR__, "..", "final_runs", "outlet_check")))
const OLD = get(ENV, "OLD_TABLE", joinpath(homedir(), "paper_results", "0_start_here", "every_layout.csv"))

# gaps and new tank length in grid cells, longest run first so the cores stay busy
const JOBS = [([2.75, 2.75], 768), ([2.0, 2.0], 704), ([3.0, 1.5], 768),
              ([2.5, 1.5], 704), ([3.5], 704), (Float64[], 640)]

# old totals of the same layouts, read before anything runs so a missing file can't waste a run
isfile(OLD) || error("can't find the old totals: $OLD")
const OLD_ROWS = readdlm(OLD, ',', String; skipstart=1)   # columns: 2 gaps, 5 run, 6 steady, 8 total power
function old_total(gaps)
    i = findall(r -> r[2] == join(gaps, " ") && r[5] == "normal" && r[6] == "true", collect(eachrow(OLD_ROWS)))
    length(i) == 1 || error("expected one old normal run of [$(join(gaps, ", "))], found $(length(i))")
    return parse(Float64, OLD_ROWS[i[1], 8])
end
const OLD_TOTALS = [old_total(g) for (g, _) in JOBS]
mkpath(OUT)

@everywhere include($ROW_FILE)

@everywhere function read_result(folder)
    d = Dict(string(a) => b for (a, b) in eachrow(readdlm(joinpath(folder, "summary.csv"), ',')))
    n = count(startswith("power_"), keys(d))
    return (; steady = string(d["steady"]) == "true", total = Float64(d["total_power"]),
              powers = [Float64(d["power_$i"]) for i in 1:n], stopped = Float64(d["average_to"]))
end

# one layout up to t = 600, then again to t = 1200 only if it hadn't settled
@everywhere function check_one(gaps, new_length, out)
    h = harvester_at(4.752)
    case = isempty(gaps) ? "single" : join(gaps, "-")
    for t_end in (600, 1200)
        finished = filter(readdir(out)) do f
            contains(f, "_row-$(case)_M") && contains(f, "_length$(new_length/16)D") &&
                endswith(f, "_tmax1200") == (t_end == 1200) && isfile(joinpath(out, f, "summary.csv"))
        end
        folder = isempty(finished) ?
            run_and_save(gaps, h; runs_dir=out, tank_height=56*16, new_length, t_max=t_end).folder :
            joinpath(out, first(finished))
        result = read_result(folder)
        (result.steady || t_end == 1200) && return result
    end
end

results = pmap(JOBS) do (gaps, new_length)
    try check_one(gaps, new_length, OUT) catch e; e end
end

lines = ["| Layout | Tank length | Old total | New total | Change | Steady | Stopped at t | Power of each harvester, front to back |",
         "|---|---|---|---|---|---|---|---|"]
for ((gaps, new_length), old, r) in zip(JOBS, OLD_TOTALS, results)
    name = isempty(gaps) ? "one harvester" : "[$(join(gaps, ", "))]"
    start = "| $name | $(new_length ÷ 16)D | $(round(old, sigdigits=5)) | "
    push!(lines, r isa Exception ? start * "FAILED | | | | $(first(sprint(showerror, r), 200)) |" :
        start * join([round(r.total, sigdigits=5), "$(round(100*(r.total/old - 1), digits=2))%", r.steady ? "yes" : "NO",
                      round(r.stopped, digits=1), join(round.(r.powers, sigdigits=4), ", ")], " | ") * " |")
end
write(joinpath(OUT, "table.md"), join(lines, "\n") * "\n")
println("\n", join(lines, "\n"), "\n\nSaved in ", joinpath(OUT, "table.md"))
# end AI-written
