# AI use log: ISEF WaterLily project

<!-- Starter drafted by Claude (claude.ai, 2026-12-20). Every row is part of what you attest to on Form 2A. Read each one, fix anything that's wrong, and write the "What I did" column yourself. -->

This log has one row for each time AI was used on this project. Raw exports and
transcripts are kept privately in `records/prompts/`, outside git, and the Record column
says which file holds the evidence for each row. This log, plus those exports (or a
dated summary where an export is lost), is the AI attachment for Form 2A.

12-21-26
Claude commited and pushed the repo to github

| Date | Tool | What the AI did | Files touched | What I did | Record |
|---|---|---|---|---|---|
| 2026-12-21 | Claude Code (Opus 5.6) | Gave Julia/Plots install commands; explained the SDF body, time step and force functions from the WaterLily 1.13.0 source; added this row | ai_log.md | | |
| 2026-12-21 | Claude Code (Opus 5.6) | Tutoring for the fixed-circle example: listed the parts the script needs and the variables to declare; explained units, Re, viscosity in grid units, vorticity, and how to choose t_end and t_avg from the lift plot (suggested a trial run to about 100 and 10-20 periods) | none | | |
| 2026-12-21 | Claude Code (Opus 5.6) | Reviewed several drafts of the circle script line by line: pointed out unit mix-ups, the distance formula, array size, vorticity scaling, plot labels, overwriting of run folders, unsaved data and the missing README credit; gave hints, function names and short code fragments for the force loop, plots and CSV saving; did not edit the script | none | | |
| 2026-12-21 | Claude Code (Opus 5.6) | Explained a terminal/Julia prompt error; looked at the plots in runs/2026-12-21_rise_circle-re100_d16 and said they looked as expected, that lift peaks level off shortly before t = 100, that drag settles near 2, and that the waves are closer together than its earlier estimate of about 6; explained how to measure the period and St by hand. Did not start any run | none | | |
| 2026-12-21 | Claude Code (Opus 5.6) | Was asked to find the period from forces.csv and did not, because CLAUDE.md does not let AI interpret results; wrote these log rows; made the git commit, on branch circle-example, and was asked to push it | ai_log.md | | |
