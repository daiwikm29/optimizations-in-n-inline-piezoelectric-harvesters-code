# AI-written (Claude Code, 2026-12-24); reviewed by D.M. on YYYY-MM-DD
# The rules study.jl uses to compare layouts. D.M. writes every function body below, from the rules
# in project_notebook.md. Claude Code wrote only the names, inputs and descriptions.
# study.jl works without them, but stops before the first step that needs one.
#
# Words used below:
#   error_size   a PERCENT, so 5.0 means 5 percent, not 0.05
#   totals       one number per window: the whole row's power in it, oldest first, at most the last 4.
#                There can be fewer than 4 if a harvester barely moves.
# end AI-written

# STUDENT

# Rule 6, cutoff: the lowest total that still counts as close to the best.
cutoff(best_total, error_size) = best_total * (1 - error_size/100)

# The row's total power in each window. windows[i] is a list of harvester i's power in each window,
# oldest first, and every list has the same length. Return one list of the same length.
row_totals(windows) = sum(windows)

# Rule 6, "might win". cutoff is the number your cutoff function returned. Return true or false.
might_win(totals, cutoff) = isempty(totals) || maximum(totals) >= cutoff

# Rule 6, "still had rising power". Return true or false. Decide what happens with fewer than 4 windows.
still_rising(totals) = length(totals) >= 4 && totals[end] > 1.02 * totals[end-3]

# Rule 5: one layout's error size, in PERCENT. The first four are that layout's total power in the
# normal, half step, finer grid and 32D tank runs. best_total is the best layout's normal total.
layout_error(normal, half, fine, tall, best_total) =
    100 * (abs(half - normal) + abs(fine - normal) + abs(tall - normal)) / best_total

# Rule 3: does layout a beat layout b? a.normal, a.fine and a.tall are a's total power in the normal
# run and the two rechecks, and the same for b. A recheck that was unsteady or missing is `nothing`
# (test for it with `a.fine === nothing`). best_total is the best normal total of any layout.
# Return one of these four: :a_wins, :b_wins, :tie, :no_verdict
function verdict(a, b, best_total, error_size)
    any(isnothing, (a.fine, a.tall, b.fine, b.tall)) && return :no_verdict
    needed = best_total * error_size/100
    a.normal - b.normal > needed && a.fine > b.fine && a.tall > b.tall && return :a_wins
    b.normal - a.normal > needed && b.fine > a.fine && b.tall > a.tall && return :b_wins
    return :tie
end

# end STUDENT
