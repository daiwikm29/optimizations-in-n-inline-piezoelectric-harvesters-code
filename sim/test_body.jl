include("body.jl")

y0[] = 2
v0[] = 0.5
t0[] = 10
t = 12f0

println(WaterLily.measure(body, WaterLily.SA[136.0, 131.0], t))