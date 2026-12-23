using WaterLily, DelimitedFiles, Dates, Statistics

const D_cells = 16 #circle diamter in grid cells
const center = (128,128) #center of the circle in grid cells

#the boxes and what is stored thorugh the loop
const y0 = Ref(0f0) # stored position, in cells
const v0 = Ref(0f0) # stored velocity
const t0 = Ref(0f0) # time when those two were stored

#how far the circle was moved
y(t) = y0[] + v0[]*(t - t0[]) #position at time t, in cells
#distacne to edge
sdf(x,t) = sqrt(sum(abs2, x .- center)) - D_cells/2
shift_map(x, t) = x - WaterLily.SA[0, y(t)]
body = AutoBody(sdf, shift_map)

#the tank
Re = 100 #Reynolds number
U = 1 #water speed in grid units
n = 24D_cells #tank length in grid cells (384)
m = 16D_cells #tank height in grid cells (256)
ν = U*D_cells/Re #viscosity in grid units
sim = Simulation((n, m), (U, 0), D_cells; ν=ν, body=body)