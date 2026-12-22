using WaterLily, Plots, Statistics
using DelimitedFiles

# settings of the circle, and water flow for the situation
diameter = 0.01 # meters
speed = 0.01 # meters per second
v_water = 1.0e-6 # kinematic viscosity of water in m^2/s at around 20 degrees C
D = 32 # diameter in grid cells, the only setting to change (16 before, 32 for the finer grid)
x_circle = 8D # distance from the inlet to the circle's center in grid cells (8 diameters)
n = x_circle + 16D # tank length in grid cells, keeps 16 diameters behind the circle
m = 16D # tank height in grid cells (16 diameters)
t_end = 300 # time is in diameters passed in flow so in this case one unit of time is 1 sec
t_avg = 230 # time to wait to start averaging the forces
Re = speed * diameter / v_water # Reynolds number
dt_sample = 0.1 # how often we save the forces

# waterlily readme example code for a circle in a flow
function circle(D; Re, n, m, x_circle, U=1)
    radius = D / 2  # 16 cells when D = 32
    center = (x_circle, m/2)  # x is set above, y is halfway up the tank
    ν = U * D / Re   # viscosity in grid units
    sdf(x, t) = sqrt(sum(abs2, x .- center)) - radius
    return Simulation((n, m), (U, 0), D; ν=ν, body=AutoBody(sdf))
end

sim = circle(D; Re, n, m, x_circle)

using Dates
folder = "runs/$(today())_rise_circle-re$(round(Int, Re))_d$(D)_x$(x_circle)_n$(n)_m$(m)_t$(t_end)"
if isdir(folder)
    error("$folder already exists. Change the new run's name")
end
mkpath(folder)

sim_step!(sim)   # exactly one time step
u = sim.flow.u[inside(sim.flow.p), 1]  # x-velocity, without the border cells
flood(u; shift=(-0.5, 0.0), clims=(-0.5, 1.5))
body_plot!(sim)
savefig("$folder/setup_check.png")

times = Float64[]
drag = Float64[]
lift = Float64[]
 
for t in dt_sample:dt_sample:t_end
    sim_step!(sim, t; remeasure=false)    # run the flow up to time t
    force = -WaterLily.total_force(sim)      # force ON the circle
    scaled = force ./ (0.5 * sim.L * sim.U^2)   # turn into coefficients
    push!(times, sim_time(sim))   # save the actual time
    push!(drag, scaled[1])   # x direction
    push!(lift, scaled[2])    # y direction
end

# save the force data and the settings
writedlm("$folder/forces.csv", [["time" "drag" "lift"]; [times drag lift]], ',')
n, m = size(inside(sim.flow.p))   # grid size without the border cells
writedlm("$folder/settings.csv", ["Re" Re; "D" D; "x_circle" x_circle; "n" n; "m" m; "dt_sample" dt_sample; "t_avg" t_avg; "t_end" t_end], ',')

settled = times .>= t_avg #true for times after t_avg

println("Mean drag coefficient: ", mean(drag[settled]))
println("Lift range: ", extrema(lift[settled]))

plot(times, [drag lift], labels=["drag" "lift"], xlabel="tU/L", ylabel="Force coefficient", ylims=(-2, 4))
vline!([t_avg], label="start averaging", linestyle=:dash)
savefig("$folder/forces.png")

ω = zeros(size(sim.flow.p)) #stores the answers as zeros
@inside ω[I] = WaterLily.curl(3, I, sim.flow.u) * sim.L / sim.U #calcs the spining
flood(ω[inside(ω)]; clims=(-10, 10))  #graphs the spinings
body_plot!(sim)
savefig("$folder/vorticity.png")

sim2 = circle(D; Re, n, m, x_circle)
sim_step!(sim2, t_avg; remeasure=false)        # skip the start-up
sim_gif!(sim2; duration=15, step=0.1, clims=(-10, 10),
         plotbody=true, verbose=false, video="$folder/wake.gif")