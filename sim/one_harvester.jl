using WaterLily, DelimitedFiles, Dates
include("body.jl")

#settings for the run
t_end = 300 #when to stop
t_avg = 230 #only average after this time

#average over time: area under the curve / total time, so longer steps count more
function time_average(t, x)
    area = sum((x[i] + x[i+1])/2 * (t[i+1] - t[i]) for i in 1:length(t)-1)
    return area / (t[end] - t[1])
end

#make the run folder first, so it stops now if the name is already used
folder = "runs/$(today())_rise_body-at-rest_re$(Re)_d$(D_cells)_t$(t_end)"
isdir(folder) && error("$folder already exists. Change the new run's name")
mkpath(folder)

#the loop
times, drag, lift = Float64[], Float64[], Float64[]
while sim_time(sim) < t_end
    sim_step!(sim) #move the water one step
    force = -WaterLily.total_force(sim) #force ON the circle
    scaled = force ./ (0.5*sim.L*sim.U^2) #turn into coefficients
    push!(times, sim_time(sim))
    push!(drag, scaled[1]) #x direction
    push!(lift, scaled[2]) #y direction
end

#save the forces and the settings
writedlm("$folder/forces.csv", [["time" "drag" "lift"]; [times drag lift]], ',')
writedlm("$folder/settings.csv", ["Re" Re; "D" D_cells; "n" n; "m" m; "t_avg" t_avg; "t_end" t_end; "x_circle" center[1]; "y_circle" center[2]], ',')

#quick results
settled = times .>= t_avg
println("Mean drag coefficient: ", time_average(times[settled], drag[settled]))
println("Lift range: ", extrema(lift[settled]))