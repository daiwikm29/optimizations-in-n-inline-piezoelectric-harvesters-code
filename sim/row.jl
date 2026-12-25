using WaterLily, DelimitedFiles, Dates, Statistics
include("harvester.jl")

function row_positions(gaps, D_cells)
    all(gaps .>= 1.5) || error("gaps must be >= 1.5")
    distances = [0; cumsum(gaps)] #turn gaps into distances, starting at 0 so now the inital gaps has been turned into postions
    xs = 8D_cells .+ round.(Int, distances .* D_cells) #distances into grid cells
    needed = xs[end] + 16D_cells
    tank_length = 4D_cells * ceil(Int, needed/(4D_cells)) 
    return xs, tank_length
end

const max_bodies = 10
const y0 = zeros(Float32, max_bodies) #y0[i] = stored position of circle i, in cells
const v0 = zeros(Float32, max_bodies) #v0[i] = stored velocity of circle i
const t0 = zeros(Float32, max_bodies) #t0[i] = time when those two were stored

# circle number i, resting at (x, y)
function make_circle(i, x, y, D_cells)
    sdf(p, t) = hypot(p[1] - x, p[2] - y) - 0.5f0 * D_cells #distance from point p to the circle's edge
    map(p, t) = @inbounds p .- WaterLily.SA[0, y0[i] + v0[i] * (t - t0[i])] #slide circle i up or down
    AutoBody(sdf, map)
end

# a row of circles, one at each x position, all resting at the same height y
function make_row(xs, y, D_cells)
    n = length(xs)
    n <= max_bodies || error("too many circles, raise max_bodies")
    for buf in (y0, v0, t0); fill!(buf, 0f0); end #every circle starts at rest
    circles = [make_circle(i, x, y, D_cells) for (i, x) in enumerate(xs)] # a list of separate circles
    row = reduce(+, circles)  # join them into one body for the water
    circles, row
end

const D_cells = 16 #circle diameter, in grid cells
const Re = 100 #Reynolds number
const tank_height = 16D_cells #in grid cells
const window_swings = 5 #swings in one window
const windows_needed = 4 #how many windows in a row must agree
const steady_limit = 0.02 #they must agree within 2%
const t_max = 600 #give up after this
const check_every = 5 #time between steady checks

# average power in each window of 5 whole swings, using only times after t_start
function window_powers(h, t, u, V, t_start)
    ups = [i for i in 2:length(u) if t[i] >= t_start && u[i-1] < 0 <= u[i]] #rows where the circle passes the middle going up
    edges = ups[1:window_swings:end] #keep every 5th one
    [average_power(h, t[a:b], V[a:b]) for (a, b) in zip(edges[1:end-1], edges[2:end])]
end

# true if the last 4 windows are all within 2% of each other
function is_steady(powers)
    length(powers) < windows_needed && return false
    recent = powers[end-windows_needed+1:end]
    maximum(recent) - minimum(recent) < steady_limit * mean(recent)
end

# AI-written (Claude Code, 2026-12-24); reviewed by D.M. on YYYY-MM-DD
# the normal tank height on a grid with D cells per diameter: the same number of diameters, so more cells
normal_height(D) = tank_height * D ÷ D_cells
# end AI-written

# run a row of harvesters until every one makes steady power
function run_row(gaps, h; t_max=t_max,
    # AI-written (Claude Code, 2026-12-23 and 2026-12-24); reviewed by D.M. on YYYY-MM-DD
    D_cells=D_cells,         # GRID TEST: cells per diameter, normally 16. Must stay above tank_height
    dt_scale=1,              # STEP TEST: 0.5 means half of WaterLily's own time step
    tank_height=normal_height(D_cells), # TANK TEST: tank height in grid cells, normally 16D_cells
    new_length=nothing,      # TANK TEST: tank length in grid cells, normally set by row_positions
    # end AI-written
)
    xs, tank_length = row_positions(gaps, D_cells)
    # AI-written (Claude Code, 2026-12-23); reviewed by D.M. on YYYY-MM-DD
    new_length === nothing || new_length >= tank_length || error("new_length must be at least $tank_length") # TANK TEST
    new_length === nothing || (tank_length = new_length) # TANK TEST: the extra length goes behind the last circle
    # end AI-written
    circles, row = make_row(xs, tank_height/2, D_cells)
    sim = Simulation((tank_length, tank_height), (1, 0), D_cells; ν=D_cells/Re, body=row)

    n = length(xs) #number of harvesters
    u, udot, V = zeros(n), zeros(n), zeros(n) #one position, velocity and voltage each
    ts = Float64[] #one list of times, shared by all
    Fs, us, udots, Vs = [[Float64[] for i in 1:n] for j in 1:4] #one list per harvester
    t_min = 100 + 2sum(gaps; init=0) #don't count any window before this
    next_check = t_min
    steady = false

    while sim_time(sim) < t_max && !steady
        # AI-written (Claude Code, 2026-12-24); reviewed by D.M. on YYYY-MM-DD
        if dt_scale != 1 # STEP TEST: shrink the next step before anything uses it
            c = sim.clock
            sim.clock = WaterLily.Clock(c.t, c.it, oftype(c.Δt, c.Δt * dt_scale), c.Δt⁰)
        end
        # end AI-written
        dt = time_from_grid(sim.clock.Δt, D_cells) #step 1: size of this step, in harvester units
        sim_step!(sim) #step 2: move the water and all the circles
        push!(ts, sim_time(sim))
        (dt > 1e-4 && all(abs.(u) .< 5)) || error("the run blew up at time $(sim_time(sim))") 
        for i in 1:n
            force = WaterLily.total_force(sim.flow, circles[i], WaterLily.time(sim), sim.clock.Δt⁰) #step 3: read the force
            F = force_from_grid(force, D_cells) #step 4: convert the force
            u[i], udot[i], V[i] = step_harvester(h, u[i], udot[i], V[i], F, dt) #step 5: move harvester i and its piezo
            y0[i] = position_to_grid(u[i], D_cells) #step 6: update circle i's boxes
            v0[i] = udot[i]
            t0[i] = WaterLily.time(sim)
            for (list, value) in ((Fs, F), (us, u[i]), (udots, udot[i]), (Vs, V[i])); push!(list[i], value); end #step 7: save
        end
        if sim_time(sim) >= next_check
            steady = all(is_steady(window_powers(h, ts, us[i], Vs[i], t_min)) for i in 1:n) #has the row settled?
            next_check += check_every
        end
    end
    return (; xs, tank_length, t_min, steady, ts, Fs, us, udots, Vs)
end

const average_time = 100 #length of the stretch used for the final power

# work done by the water on one harvester: force * distance moved, added over all steps
energy_in(F, u) = sum(F[j+1] * (u[j+1] - u[j]) for j in 1:length(u)-1)

# energy lost to the damper over the whole run
energy_lost(h, t, udot) = sum(h.C * (udot[j]^2 + udot[j+1]^2)/2 * (t[j+1] - t[j]) for j in 1:length(t)-1)

# energy held in the motion, the spring and the piezo at one moment
stored_energy(h, u, udot, V) = 0.5*h.M*udot^2 + 0.5*h.K*u^2 + 0.5*h.Cp*V^2

# power for each harvester, the total, and an energy check for each
function row_results(r, h)
    r.ts[end] > r.t_min || error("the run is too short to average")
    t_start = max(r.t_min, r.ts[end] - average_time) #same stretch for every harvester
    k = findall(r.ts .>= t_start) #rows inside that stretch
    n = length(r.us) #number of harvesters

    powers = [average_power(h, r.ts[k], r.Vs[i][k]) for i in 1:n]
    total = sum(powers)

    T = r.ts[end] - r.ts[1] #length of the whole run
    energy_error = zeros(n) #one energy check per harvester, in percent
    for i in 1:n
        E_in = energy_in(r.Fs[i], r.us[i])
        E_resistor = average_power(h, r.ts, r.Vs[i]) * T
        E_damper = energy_lost(h, r.ts, r.udots[i])
        E_stored = stored_energy(h, r.us[i][end], r.udots[i][end], r.Vs[i][end]) -
                   stored_energy(h, r.us[i][1], r.udots[i][1], r.Vs[i][1])
        energy_error[i] = 100 * abs(E_in - (E_resistor + E_damper + E_stored)) / abs(E_in)
    end

    println(r.steady ? "STEADY" : "NOT STEADY", ", averaged from t = ", round(t_start, digits=1), " to ", round(r.ts[end], digits=1))
    for i in 1:n
        println("Harvester $i: power = ", round(powers[i], sigdigits=4), ", energy error = ", round(energy_error[i], sigdigits=2), " %")
    end
    println("Total power = ", round(total, sigdigits=4))
    return (; powers, total, t_start, energy_error)
end

# AI-written (Claude Code, 2026-12-23); reviewed by D.M. on YYYY-MM-DD
# Glue only: calls D.M.'s run_row and row_results, then saves everything in a new folder.
# label is "rise" before the ISEF forms are signed and "isef" after
# Updated 2026-12-24: grid, time step and maximum time options. Anything not normal goes in the folder name.
function run_and_save(gaps, h; label="rise", t_max=t_max, runs_dir=joinpath(@__DIR__, "..", "final_runs"),
    D_cells=D_cells,         # GRID TEST
    dt_scale=1,              # STEP TEST
    tank_height=normal_height(D_cells), # TANK TEST
    new_length=nothing,      # TANK TEST
)
    label in ("rise", "isef") || error("label must be \"rise\" or \"isef\"")
    case = isempty(gaps) ? "single" : join(gaps, "-")
    folder = joinpath(runs_dir, "$(today())_$(label)_row-$(case)_M$(h.M)_C$(h.C)_K$(h.K)_theta$(h.Θ)_R$(h.R)")
    tank_height == 16D_cells || (folder *= "_height$(tank_height / D_cells)D") # TANK TEST
    new_length === nothing || (folder *= "_length$(new_length / D_cells)D")    # TANK TEST
    D_cells == 16 || (folder *= "_D$(D_cells)")                                # GRID TEST
    dt_scale == 1 || (folder *= "_dt$(dt_scale)")                              # STEP TEST
    t_max == 600 || (folder *= "_tmax$(t_max)")
    D_cells % 8 == 0 || error("D_cells must be a multiple of 8")               # GRID TEST
    0 < dt_scale <= 1 || error("dt_scale must be above 0 and at most 1")       # STEP TEST
    tank_height % 4D_cells == 0 || error("tank_height must be a multiple of 4D_cells") # TANK TEST
    new_length === nothing || new_length % 4D_cells == 0 || error("new_length must be a multiple of 4D_cells") # TANK TEST
    ispath(folder) && error("$folder already exists") # checked before the run, so no time is wasted

    r = run_row(gaps, h; t_max=t_max,
        D_cells=D_cells,         # GRID TEST
        dt_scale=dt_scale,       # STEP TEST
        tank_height=tank_height, # TANK TEST
        new_length=new_length,   # TANK TEST
    )
    n = length(r.xs)
    mkpath(folder)

    # one file per harvester, saved first so a later error can't lose the run
    for i in 1:n
        writedlm(joinpath(folder, "harvester_$i.csv"),
                 [["time" "lift" "displacement" "velocity" "voltage" "power"];
                  r.ts r.Fs[i] r.us[i] r.udots[i] r.Vs[i] r.Vs[i].^2 ./ h.R], ',')
    end

    steps = diff(r.ts) # the time step changes during a run, so save its range
    writedlm(joinpath(folder, "settings.csv"),
             ["gaps_asked" join(gaps, " "); "gaps_used" join(diff(r.xs) ./ D_cells, " "); "x_cells" join(r.xs, " ");
              "backend" WaterLily.backend; "threads" Threads.nthreads();
              "Re" Re; "D_cells" D_cells; "n" r.tank_length; "m" tank_height;
              "M" h.M; "C" h.C; "K" h.K; "theta" h.Θ; "Cp" h.Cp; "R" h.R;
              "dt_scale" dt_scale; "dt_mean" mean(steps); "dt_min" minimum(steps); "dt_max" maximum(steps);
              "t_max" t_max; "t_min" r.t_min; "average_time" average_time; "check_every" check_every;
              "window_swings" window_swings; "windows_needed" windows_needed; "steady_limit" steady_limit], ',')

    q = row_results(r, h)
    k = r.ts .>= q.t_start # same rows that row_results averaged
    summary = Any["steady" r.steady; "average_from" q.t_start; "average_to" r.ts[end]; "total_power" q.total]
    for i in 1:n
        summary = [summary;
                   "power_$i" q.powers[i];
                   "amplitude_$i" amplitude(r.us[i][k]);
                   "frequency_$i" frequency(r.ts[k], r.us[i][k]);
                   "energy_error_percent_$i" q.energy_error[i]]
    end
    writedlm(joinpath(folder, "summary.csv"), summary, ',')
    println("Saved in ", normpath(folder))
    return (; folder, r, q)
end
# end AI-written

# the harvester at a given tuning U*
function harvester_at(ustar)
    M = 2.5                      # mass, same at every tuning
    ω = 2π / ustar               # natural frequency
    K = M * ω^2                  # stiffness that gives that frequency
    Θ = sqrt(0.0597 * K)         # keeps the coupling ratio Θ²/(K*Cp) at 0.0597
    R = 0.70 * ustar / 4.752     # keeps R*Cp*ω the same at every tuning
    return Harvester(; M, C = 0.0, K, Θ, Cp = 1.0, R)
end