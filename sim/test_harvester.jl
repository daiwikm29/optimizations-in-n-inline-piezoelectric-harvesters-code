# AI-written (Claude Code, 2026-12-22); reviewed by D.M. on YYYY-MM-DD
# Tests of the harvester with no water (WaterLily is not used).
# Run from the repo root:  julia +1.11.9 --project=sim sim/test_harvester.jl
# A test shows as "Broken" (skipped) until its blanks below are filled in.
#
# These tests need one function that D.M. writes in harvester.jl:
#     step_harvester(h, u, udot, V, F, dt)  ->  returns (u, udot, V) one time step later
using Test
include("harvester.jl")

# Made-up numbers for testing only, not the real harvester.
const DT = 0.01
make(; M=2.0, C=0.0, K=5.0, Θ=0.0, Cp=1.0, R=3.0) = Harvester(; M, C, K, Θ, Cp, R)
# end AI-written


# ---------------------------------------------------------------------------
# STUDENT: replace each `nothing`. Write these BEFORE looking at any results.
# Worked out with help from Claude (AI).
# Use h.M, h.C, h.K, h.Θ, h.Cp and h.R in the formulas.
# ---------------------------------------------------------------------------

# Test 2: time for one full bounce, spring and mass only
expected_period(h) = 2pi*sqrt(h.M/h.K)  # period of a mass-spring system

# Test 3: (height of one peak) / (height of the peak before it), with damping
function expected_peak_ratio(h)
    decay = h.C/(2h.M)                      # how fast the height shrinks
    period = 2pi/sqrt(h.K/h.M - decay^2)    # time between peaks, slightly longer because of damping
    return exp(-decay*period)               # fraction of the height kept each bounce
end

# Test 4: voltage after time t, starting from V0, with no motion
expected_voltage(h, V0, t) = V0*exp(-t/(h.R*h.Cp))  # voltage decay in an RC circuit

# Test 5: where the harvester comes to rest under a constant force F
expected_rest_position(h, F) = F/h.K  # spring stretches until the spring force balances the constant force

# Test 6: time for one full bounce when R is enormous
expected_open_period(h) = expected_period(h) / sqrt(1 + h.Θ^2/(h.K*h.Cp))  # trapped charge acts like extra stiffness, so each bounce takes less time

# Test 7: energy held in the motion, the spring and the capacitor, added together
stored_energy(h, u, udot, V) = 0.5*h.M*udot^2 + 0.5*h.K*u^2 + 0.5*h.Cp*V^2  # kinetic + spring + capacitor energy
# Test 7: energy per second lost to the damper
damper_loss_rate(h, udot) = h.C*udot^2  # power lost to the damper

# Test 8: average power for a steady voltage V, and for a sine wave of height A
expected_power_steady(h, V) = V^2/h.R
expected_power_sine(h, A) = A^2/(2h.R)

# Test 9: how many times smaller the error gets when dt is cut in half
expected_halving_ratio() = 16.0  # RK4 is fourth-order, so error shrinks by 2^4 = 16 when dt is halved

# Largest error allowed in each test, as a fraction (0.01 means 1%).
# For `rest`, it is the largest movement allowed.
tol = (rest = 1e-12, period = 0.001, damping = 0.001, circuit = 0.001,
       push = 0.001, open = 0.001, energy = 0.001, power = 0.001,
       halving = 0.1, units = 0.001)

# ---------------------------------------------------------------------------
# end STUDENT
# ---------------------------------------------------------------------------


# AI-written (Claude Code, 2026-12-22); reviewed by D.M. on YYYY-MM-DD

# Call step_harvester over and over and save everything. F is a function of time,
# held constant during each step.
function run_harvester(h; u0=0.0, udot0=0.0, V0=0.0, F=t->0.0, dt=DT, t_end=20.0)
    n = round(Int, t_end/dt)
    t = [i*dt for i in 0:n]
    u, udot, V = zeros(n+1), zeros(n+1), zeros(n+1)
    u[1], udot[1], V[1] = u0, udot0, V0
    for i in 1:n
        u[i+1], udot[i+1], V[i+1] = step_harvester(h, u[i], udot[i], V[i], F(t[i]), dt)
    end
    return (; t, u, udot, V)
end

# Average time between upward crossings of zero
function measured_period(t, x)
    c = [t[i] - x[i]*(t[i+1]-t[i])/(x[i+1]-x[i]) for i in 1:length(x)-1 if x[i] < 0 <= x[i+1]]
    return length(c) < 2 ? NaN : (c[end]-c[1])/(length(c)-1)
end

# Heights of the peaks
peaks(x) = [x[i] for i in 2:length(x)-1 if x[i-1] < x[i] >= x[i+1]]

# Area under a curve (trapezoid rule)
area(t, y) = sum((y[i]+y[i+1])/2*(t[i+1]-t[i]) for i in 1:length(t)-1)

# Print measured and expected, then test. Skips if a blank is not filled in.
function check(name, measured, expected, tolerance)
    if expected === nothing || tolerance === nothing
        println(rpad(name, 34), "skipped: fill in the STUDENT section")
        @test_skip false
    else
        err = abs(measured-expected)/abs(expected)
        println(rpad(name, 34), "measured ", round(measured, sigdigits=6),
                "   expected ", round(expected, sigdigits=6),
                "   error ", round(100err, sigdigits=3), "%")
        @test err <= tolerance
    end
end

@testset "Harvester without water" begin

    @testset "8. average power" begin
        h = make()
        t = collect(0:DT:10)
        check("8a. steady voltage", average_power(h, t, fill(1.5, length(t))),
              expected_power_steady(h, 1.5), tol.power)
        check("8b. sine voltage", average_power(h, t, [1.5sin(2π*s) for s in t]),
              expected_power_sine(h, 1.5), tol.power)
    end

    if !isdefined(Main, :step_harvester)
        println("Tests 1-7, 9 and 10 skipped: write step_harvester in harvester.jl first")
        @test_skip false
    else
        @testset "1. nothing in, nothing out" begin
            r = run_harvester(make(C=0.3, Θ=0.8))
            biggest = maximum(abs, [r.u; r.udot; r.V])
            println(rpad("1. at rest", 34), "largest value ", biggest)
            tol.rest === nothing ? (@test_skip false) : (@test biggest <= tol.rest)
        end

        @testset "2. spring only" begin
            h = make()
            r = run_harvester(h; u0=1.0, t_end=40.0)
            check("2a. bounce time", measured_period(r.t, r.u), expected_period(h), tol.period)
            p = peaks(r.u)
            check("2b. last peak / first peak", length(p) < 2 ? NaN : p[end]/p[1], 1.0, tol.period)
        end

        @testset "3. damping" begin
            h = make(C=0.3)
            p = peaks(run_harvester(h; u0=1.0, t_end=30.0).u)
            check("3. peak ratio", length(p) < 2 ? NaN : (p[end]/p[1])^(1/(length(p)-1)),
                  expected_peak_ratio(h), tol.damping)
        end

        @testset "4. circuit only" begin
            h = make(Cp=2.0)
            r = run_harvester(h; V0=1.0, t_end=6.0)
            check("4. voltage left", r.V[end], expected_voltage(h, 1.0, r.t[end]), tol.circuit)
        end

        @testset "5. constant push" begin
            h = make(C=2.0, Θ=0.8)
            r = run_harvester(h; F=t->1.5, t_end=100.0)
            check("5. rest position", r.u[end], expected_rest_position(h, 1.5), tol.push)
        end

        @testset "6. enormous R" begin
            h = make(Θ=1.5, Cp=1.3, R=1e9)
            r = run_harvester(h; u0=1.0, V0=1.5/1.3, t_end=40.0)
            check("6. bounce time", measured_period(r.t, r.u), expected_open_period(h), tol.open)
        end

        @testset "7. energy budget" begin
            h = make(C=0.3, Θ=0.8, Cp=1.3)
            r = run_harvester(h; u0=0.5, F=t->1.5sin(1.2t), t_end=30.0)
            E1 = stored_energy(h, r.u[1], r.udot[1], r.V[1])
            E2 = stored_energy(h, r.u[end], r.udot[end], r.V[end])
            if E1 === nothing || damper_loss_rate(h, 1.0) === nothing
                check("7. energy", NaN, nothing, tol.energy)
            else
                work = sum(1.5sin(1.2r.t[i])*(r.u[i+1]-r.u[i]) for i in 1:length(r.t)-1)
                damper = area(r.t, [damper_loss_rate(h, v) for v in r.udot])
                resistor = average_power(h, r.t, r.V)*(r.t[end]-r.t[1])
                check("7. energy out vs in", (E2-E1) + damper + resistor, work, tol.energy)
            end
        end

        @testset "9. smaller time step" begin
            h = make(C=0.3, Θ=0.8)
            last_u(dt) = run_harvester(h; u0=1.0, dt, t_end=8.0).u[end]
            a, b, c = last_u(0.1), last_u(0.05), last_u(0.025)
            check("9. error shrinks by", abs(a-b)/abs(b-c), expected_halving_ratio(), tol.halving)
        end

        @testset "10. SI vs dimensionless" begin
            si = (M=0.37, C=0.21, K=53.0, Θ=1.7e-3, Cp=4.1e-8, R=2.3e5)
            ρ, U, D, L = 998.0, 0.43, 0.017, 0.23
            h_si, h = Harvester(; si...), dimensionless(; si..., ρ, U, D, L)
            a = run_harvester(h_si; u0=0.3D, dt=DT*D/U, t_end=20D/U)
            b = run_harvester(h; u0=0.3)
            check("10. power in watts", power_in_watts(average_power(h, b.t, b.V); ρ, U, D, L),
                  average_power(h_si, a.t, a.V), tol.units)
        end
    end
end
# end AI-written