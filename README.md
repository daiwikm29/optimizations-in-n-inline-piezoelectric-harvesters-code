# Optimizing Spacing in Rows of N Inline Piezoelectric Harvesters

Simulation code for a research project by Daiwik Malhotra. The project looks for patterns in the best spacing of *n* piezoelectric energy harvesters placed one behind another in flowing water, with both regular (equal) and irregular (unequal) gaps.

![Best steady even gaps for two through six harvesters, in order, are 3.5D, 2.75D, 2.5D, 2.75D and 2.5D. The point for six is hollow because only 4 of its 22 rows became steady.](figures/even-spacing-2-to-6.svg)

## The idea

When a piezoelectric harvester stands in flowing water, the flow makes it sway from side to side. That motion puts mechanical stress on a piezoelectric material, which turns some of it into electrical energy.

Each harvester also leaves a wake behind it. The wake changes how much energy the harvesters downstream make, for better or for worse, so the spacing between them matters. This project simulates rows with different numbers of harvesters to see whether the best layouts follow a pattern as the row grows.

## Why WaterLily

An earlier version of this project, also by Daiwik Malhotra, asked a similar question using reduced-order models, which estimate the wake with formulas. Those models had many problems. This version uses [WaterLily.jl](https://github.com/WaterLily-jl/WaterLily.jl) to simulate the water flow itself. The wake is calculated instead of estimated, but each run takes longer.

## How it works

1. WaterLily moves the water forward one small time step.
2. The code reads the sideways force of the water on the harvester.
3. The harvester equations (motion and circuit) give its new position, speed and voltage.
4. The cylinder in the water moves to match, and the loop repeats.

The result is the average electrical power once the motion has settled. The simulations are 2D, at a Reynolds number of 100, in dimensionless units.

## Files

| File | What it does |
| --- | --- |
| `sim/harvester.jl` | Harvester equations, unit conversions and average power |
| `sim/row.jl` | Runs one row of harvesters in the flow and works out its power |
| `sim/run_sweep.jl` | Runs many layouts at once and saves the results |
| `sim/study.jl` | Runs the whole search for the best layout of *n* harvesters |
| `sim/study_rules.jl` | The rules used to compare layouts |
| `sim/optimizer.jl` | Searches for the gaps that give the most power |
| `sim/replay_optimizer.jl` | Replays the optimizer on finished results to see where it ends up |
| `sim/outlet_check.jl` | Repeats key layouts in a longer tank |
| `sim/plot_layouts.jl` | Plots finished layouts on top of each other to compare them |
| `sim/body.jl` | The cylinder that can move in the flow |
| `sim/circle_example.jl` | Flow past a fixed circle, used to choose the grid and tank size |
| `sim/one_harvester.jl` | Check: the movable cylinder held still should match the fixed circle |
| `sim/coupled_harvester.jl` | One harvester coupled to the water, with the piezo off (Run A) or on (Run B) |
| `sim/test_harvester.jl` | Tests of the harvester with no water |
| `sim/test_body.jl` | Check of the cylinder's position and speed |
| `sim/test_run_sweep.jl`, `sim/test_study.jl`, `sim/test_optimizer.jl`, `sim/test_replay_optimizer.jl` | Tests of the sweep, study and optimizer code, using made-up data |
| `project_notebook.md` | Research notebook: decisions and results, by date |
| `ai_log.md` | Record of AI use |

The main results are saved in `final_runs/`, and earlier runs are in `runs/`. Neither folder is tracked by git.

## Running it

You need Julia 1.11.9. From the main folder of the repo, install the packages:

```bash
julia +1.11.9 --project=sim -e 'using Pkg; Pkg.instantiate()'
```

Run the harvester tests (no water, quick):

```bash
julia +1.11.9 --project=sim sim/test_harvester.jl
```

Run one harvester in the flow:

```bash
julia +1.11.9 --project=sim sim/coupled_harvester.jl
```

The settings are at the top of `coupled_harvester.jl`. It stops if a run folder with the same name already exists, so no result is overwritten.

## Status

The simulations of rows of 2 to 5 harvesters, with even and uneven gaps, are finished for now. Longer rows and other Reynolds numbers are planned next.

## AI use

AI tools helped with parts of this project. AI-written code is labeled in the files, and AI use is recorded in `ai_log.md`. This README was written by Daiwik Malhotra and edited and polished with Claude.