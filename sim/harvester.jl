#create new type of object called harvester (all six values are dimensionless)
Base.@kwdef struct Harvester
    M::Float64   # mass, without added water
    C::Float64   # structural damping coefficient
    K::Float64   # stiffness
    Θ::Float64   # electromechanical coupling
    Cp::Float64  # piezo capacitance (always 1 with the voltage scale used below)
    R::Float64   # load resistance
end

#turn real SI values into a dimensionless harvester
#idea: divide each value by a scale with the same units, so the units cancel
#D = real diameter in meters, L = real cylinder length in meters (not sim.L)
function dimensionless(; M, C, K, Θ, Cp, R, ρ, U, D, L)
    t0 = D / U
    F0 = ρ * U^2 * D * L
    E0 = F0 * D              # energy scale
    V0 = sqrt(E0 / Cp)       # voltage scale
    P0 = F0 * U              # power scale
    return Harvester(
        M  = M * D / (F0 * t0^2),
        C  = C * U / F0,
        K  = K * D / F0,
        Θ  = Θ * V0 / F0,
        Cp = Cp * V0^2 / E0, # equals 1
        R  = R * P0 / V0^2,
    )
end

#turn WaterLily's grid values into dimensionless ones (D_cells = diameter in grid cells)
force_from_grid(total_force, D_cells) = -total_force[2]/D_cells  # WaterLily's force -> our force; the minus fixes its backwards sign, so don't add another
time_from_grid(dt, D_cells) = dt/D_cells  # WaterLily's step size -> our step size; don't use on sim_time(sim), it's already converted
position_to_grid(u, D_cells) = u*D_cells  # our position (in diameters) -> WaterLily's position (in grid squares)

#equation 1 (motion): from Newton's second law, mass * acceleration = sum of forces
acceleration(h, u, udot, V, F) = (F - h.C*udot - h.K*u - h.Θ*V)/h.M

#equation 2 (circuit): from conservation of charge, current made = current through R + current charging Cp
voltage_rate(h, V, udot) = (h.Θ*udot - V/h.R)/h.Cp

#equation 3 (average power): from P = V^2/R, added up over time and divided by the total time
function average_power(h, t, V)
    T = t[end] - t[1]   # total time: last time minus first time
    #each step: average of V^2/R at its start and end, times the step's length
    energy = sum((V[i]^2 + V[i+1]^2) / (2h.R) * (t[i+1] - t[i]) for i in 1:length(t)-1)
    return energy / T   # energy / time = power
end

#turn dimensionless power back into watts: multiply by the power scale, F0*U = ρ*U^3*D*L
#only valid if the real U and D give the same Reynolds number as the simulation (100)
power_in_watts(P; ρ, U, D, L) = P*ρ*U^3*D*L


#move the harvester forward by one time step dt (RK4 method), returns the new (u, udot, V)
function step_harvester(h, u, udot, V, F, dt)
    rates(s) = (s[2], acceleration(h, s[1], s[2], s[3], F), voltage_rate(h, s[3], s[2]))  # how fast u, udot and V change
    s  = (u, udot, V)    # where we are now
    k1 = rates(s)          # rates at the start of the step
    k2 = rates(s .+ dt/2 .* k1)  # rates at the middle, using k1 to get there
    k3 = rates(s .+ dt/2 .* k2)     # rates at the middle again, using the better k2
    k4 = rates(s .+ dt .* k3)          # rates at the end, using k3 to get there
    return s .+ dt/6 .* (k1 .+ 2 .* k2 .+ 2 .* k3 .+ k4)  # weighted average of the rates * dt, added to s
end
