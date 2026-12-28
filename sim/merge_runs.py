# AI-written (Claude Code, 2026-12-27); reviewed by D.M. on YYYY-MM-DD
"""Copies sweeps from several machines into one folder. The sources are only read.

  python3 sim/merge_runs.py NEW_FOLDER name=runs_folder name=runs_folder ...
      makes a new folder with everything in it
  python3 sim/merge_runs.py --add RUNS_FOLDER 3,4 name=runs_folder ...
      adds only the missing layouts for those numbers of harvesters to a folder that study.jl is using,
      so study finds them and doesn't run them again. It never changes or replaces a layout already there.
      added.csv in RUNS_FOLDER lists what was added.

Only sweeps with a 56D or 112D tank are copied. Folders listed first win. If a layout was run twice, the first one is kept, and the difference in total
power is written to duplicates.csv. sources.csv says which machine every layout came from.
Only layouts that are in a summary.csv and have all their files are copied.
"""
import csv, math, os, re, shutil, sys
from pathlib import Path

HEADER = 'gaps,total_power,steady,seconds,finished,power,amplitude,frequency'
DAY = r'\d{4}-\d{2}-\d{2}_(?:rise|isef)_row-'


def read(sweep, n):
    """gaps -> (line, layout folder)"""
    text = (sweep / 'summary.csv').read_text()
    lines = text[:text.rfind('\n') + 1].splitlines()              # a live run may be writing its last line
    if not lines or lines[0] != HEADER:
        sys.exit(f'Unexpected header in {sweep}')
    folders = {}
    layouts = sweep / 'layouts'                                    # missing if a sweep has only just started
    for d in sorted(layouts.iterdir()) if layouts.is_dir() else []:
        m = re.match(DAY + r'([\d.-]+)_M', d.name)
        if m:
            folders.setdefault(m[1], []).append(d)
    found = {}
    for line in lines[1:]:
        c = line.split(',')
        if len(c) != 8 or c[2] not in ('true', 'false') or not math.isfinite(float(c[1])):
            sys.exit(f'Broken line in {sweep}: {line[:80]}')
        if c[0] in found:
            continue
        need = [f'harvester_{i}.csv' for i in range(1, n + 1)] + ['settings.csv', 'summary.csv']
        for d in folders.get(c[0].replace(' ', '-'), []):
            if not all((d / f).is_file() and (d / f).stat().st_size for f in need):
                continue
            with (d / 'summary.csv').open() as f:
                saved = {r[0]: r[1] for r in csv.reader(f)}
            if saved['steady'] == c[2] and math.isclose(float(saved['total_power']), float(c[1]), rel_tol=1e-9):
                found[c[0]] = (line, d)
                break
        else:
            sys.exit(f'No complete files matching {c[0]} in {sweep}')
    return found


def settings(d):
    with (d / 'settings.csv').open() as f:
        s = {r[0]: r[1] for r in csv.reader(f)}
    return {k: v for k, v in s.items() if k not in ('dt_mean', 'dt_min', 'dt_max', 'threads')}


def find_sweeps(root):
    return sorted(p.parent for p in root.glob('rise_sweep_*/summary.csv') if re.search(r'_height(56|112)D', p.parent.name))


def harvesters(sweep):
    return int(re.match(r'rise_sweep_n(\d+)_', sweep.name)[1])


def append(path, text):
    """one write, so a sweep adding a line at the same moment can't get mixed up with it"""
    f = os.open(path, os.O_WRONLY | os.O_APPEND | os.O_CREAT, 0o644)
    try:
        os.write(f, text.encode())
    finally:
        os.close(f)


def add(args):
    if len(args) < 3 or not re.fullmatch(r'[2-8](,[2-8])*', args[1]) or any('=' not in a for a in args[2:]):
        sys.exit(__doc__)
    dest, wanted = Path(args[0]), {int(n) for n in args[1].split(',')}
    if not dest.is_dir():
        sys.exit(f'{dest} does not exist')
    total = 0
    for name, root in (a.split('=', 1) for a in args[2:]):
        sweeps = [s for s in find_sweeps(Path(root)) if harvesters(s) in wanted]
        if not sweeps:
            sys.exit(f'No 56D sweeps for {args[1]} harvesters in {root}')
        for sweep in sweeps:
            n, target = harvesters(sweep), dest / sweep.name
            there = read(target, n) if (target / 'summary.csv').exists() else {}
            new = [(g, line, d) for g, (line, d) in read(sweep, n).items() if g not in there]
            if new:                                                # settings must match what is already there
                for g, (line, d) in list(there.items())[:1]:
                    a, b = settings(d), settings(new[0][2])
                    differ = [k for k in a if k not in ('gaps_asked', 'gaps_used', 'x_cells', 'n', 't_min') and a[k] != b.get(k)]
                    if differ:
                        sys.exit(f'{sweep.name} has different settings in {name}: {differ}')
            (target / 'layouts').mkdir(parents=True, exist_ok=True)
            if not (target / 'summary.csv').exists():
                append(target / 'summary.csv', HEADER + '\n')
            for g, line, d in new:
                final, half = target / 'layouts' / d.name, target / 'layouts' / f'.copying_{os.getpid()}'
                if final.exists():
                    sys.exit(f'{final} is already there but not in summary.csv. It may still be saving. Try again in a minute.')
                shutil.copytree(d, half)
                half.rename(final)                                 # the files are complete before the layout is listed
                append(target / 'summary.csv', line + '\n')
                append(dest / 'added.csv', f'{sweep.name},{g},{name}\n')
            total += len(new)
            print(f'{sweep.name}: added {len(new)} from {name}, {len(there)} were there already')
    print(f'Added {total} layouts to {dest}')


def main(args):
    if args[:1] == ['--add']:
        return add(args[1:])
    if len(args) < 2 or any('=' not in a for a in args[1:]):
        sys.exit(__doc__)
    new = Path(args[0])
    if new.exists():
        sys.exit(f'{new} already exists. Choose a new name.')
    sources = [(a.split('=', 1)[0], Path(a.split('=', 1)[1])) for a in args[1:]]
    plan, repeats = {}, []
    for name, root in sources:
        sweeps = find_sweeps(root)
        if not sweeps:
            sys.exit(f'No 56D sweeps in {root}')
        for sweep in sweeps:
            n = harvesters(sweep)
            kept = plan.setdefault(sweep.name, {})
            for gaps, (line, d) in read(sweep, n).items():
                if gaps not in kept:
                    kept[gaps] = (line, d, name)
                    continue
                old_line, old_d, old_name = kept[gaps]
                if settings(old_d) != settings(d):
                    sys.exit(f'{gaps} in {sweep.name} has different settings on {old_name} and {name}')
                a, b = old_line.split(','), line.split(',')
                repeats.append([sweep.name, gaps, old_name, name, a[1], b[1], f'{100 * (float(b[1]) / float(a[1]) - 1):.4f}', a[2], b[2]])
    new.mkdir(parents=True)
    with (new / 'sources.csv').open('w', newline='') as f:
        out = csv.writer(f)
        out.writerow(['sweep', 'gaps', 'machine'])
        for sweep, kept in plan.items():
            (new / sweep / 'layouts').mkdir(parents=True)
            for gaps, (line, d, name) in kept.items():
                shutil.copytree(d, new / sweep / 'layouts' / d.name)
                out.writerow([sweep, gaps, name])
            (new / sweep / 'summary.csv').write_text('\n'.join([HEADER] + [k[0] for k in kept.values()]) + '\n')
            print(f'{sweep}: {len(kept)} layouts, {sum(k[0].split(",")[2] == "true" for k in kept.values())} steady')
    with (new / 'duplicates.csv').open('w', newline='') as f:
        out = csv.writer(f)
        out.writerow(['sweep', 'gaps', 'kept', 'not_kept', 'kept_power', 'other_power', 'difference_percent', 'kept_steady', 'other_steady'])
        out.writerows(repeats)
    differ = sum(r[7] != r[8] for r in repeats)
    print(f'{len(repeats)} layouts were run twice. Largest difference {max((abs(float(r[6])) for r in repeats), default=0):.4f}%. '
          f'{differ} were steady on one machine only. See duplicates.csv.')


if __name__ == '__main__':
    main(sys.argv[1:])
# end AI-written
