using WaterLily, DelimitedFiles, Dates
include("body.jl")
include("harvester.jl")


#settings for the run
half_step = false # true = half-size time steps, false = normal
run_name = "B" # A is no peizo while B is with it on
t_end = 300 #when to stop
t_avg = 230 #only average after this time
h = Harvester(
    M = 2.5, # mass from Shiels et al. 2001 in which we account for the fact that we are diving by two so we will use one half of sheils values for the dmaping and the stiffness
    C = 0.0, # damping from Shiels et al. 2001
    K = 4.37, # stiffness from Shiels et al. 2001
    Θ  = run_name == "A" ? 0.0 : 0.511, # peizo coupling, ratio from Song et al
    Cp = 1.0, # peizo capacitance, alwyays 1
    R = 0.70 # resistor ratio from song et al 
)

#making the folder
folder = "runs/$(today())_rise_coupled_$(run_name)_M$(h.M)_K$(h.K)_theta$(h.Θ)_R$(h.R)$(half_step ? "_halfdt" : "")"
isdir(folder) && error("$folder already exists")
mkpath(folder)

#starting values
u, udot, V = 0.0, 0.0, 0.0
ts, Fs, us, udots, Vs, Ps = Float64[], Float64[], Float64[], Float64[], Float64[], Float64[]

#the loop dun dun duhhhhh
while sim_time(sim) < t_end
    global u, udot, V
        # AI-written (Claude Code, 2026-12-23); reviewed by D.M. on YYYY-MM-DD
    if half_step # WaterLily picks a new step every time, so halve it every time
        c = sim.clock
        sim.clock = WaterLily.Clock(c.t, c.it, c.Δt/2, c.Δt⁰)
    end
    # end AI-written
    dt_grid = sim.clock.Δt # step 1: read the next step size  (you already have this line)
    dt_grid = sim.clock.Δt # step 1: read the next step size
    sim_step!(sim) # step 2: move the water and circle
    force = WaterLily.total_force(sim)  # step 3: read the force
    F  = force_from_grid(force, D_cells) # step 4: convert to harvester units
    dt = time_from_grid(dt_grid, D_cells)
    u, udot, V = step_harvester(h, u, udot, V, F, dt) # step 5: move the harvester and piezo
    y0[] = position_to_grid(u, D_cells)  # step 6: update the boxes
    v0[] = udot
    t0[] = WaterLily.time(sim)
    push!(ts, sim_time(sim)) # step 7: save everything
    push!(Fs, F)
    push!(us, u)
    push!(udots, udot)
    push!(Vs, V)
    push!(Ps, V^2/h.R)
end

writedlm("$folder/results.csv", [["time" "force" "u" "udot" "V" "power"]; ts Fs us udots Vs Ps], ',')
writedlm("$folder/settings.csv", ["Re" Re; "D_cells" D_cells; "n" n; "m" m; "M" h.M; "C" h.C; "K" h.K;
                                  "theta" h.Θ; "Cp" h.Cp; "R" h.R; "t_end" t_end; "t_avg" t_avg; "half_step" half_step], ',')

                                  # AI-written (Claude Code, 2026-12-22); reviewed by D.M. on YYYY-MM-DD
# Glue only: picks the rows, calls D.M.'s functions, prints and saves the answers.

# Results: only the rows after the motion is steady
settled = ts .>= t_avg
t_s, u_s, V_s = ts[settled], us[settled], Vs[settled]

amp   = amplitude(u_s)              # swing from the middle, in diameters
freq  = frequency(t_s, u_s)         # swings per unit of time
power = average_power(h, t_s, V_s)  # average power to the resistor, dimensionless

# Energy check: every saved row, from the first to the last
T_all    = ts[end] - ts[1]
E_water  = energy_in(Fs, us)
E_damper = time_average(ts, [damper_loss_rate(h, v) for v in udots]) * T_all
E_resist = average_power(h, ts, Vs) * T_all
E_stored = stored_energy(h, us[end], udots[end], Vs[end]) - stored_energy(h, us[1], udots[1], Vs[1])
E_used   = E_damper + E_resist + E_stored

summary = ["amplitude" amp; "frequency" freq; "average_power" power;
           "energy_from_water" E_water; "energy_to_damper" E_damper;
           "energy_to_resistor" E_resist; "energy_stored" E_stored;
           "energy_used_total" E_used; "energy_difference" E_water - E_used]
writedlm("$folder/summary.csv", summary, ',')
for i in 1:size(summary, 1)
    println(rpad(summary[i, 1], 22), summary[i, 2])
end
# end AI-written