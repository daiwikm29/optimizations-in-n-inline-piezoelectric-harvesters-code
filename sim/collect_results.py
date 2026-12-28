# AI-written (Claude Code, 2026-12-28); reviewed by D.M. on YYYY-MM-DD
"""Copies the main results into one tidy folder. The runs themselves are only read, never moved or changed.

  python3 sim/collect_results.py OUT 3,4=final_runs 5=final_runs/overnight5
      adds the results for those numbers of harvesters. Run it again later to add more.
  python3 sim/collect_results.py OUT mac
      adds the code, the notebook, the AI log and the earlier tests from this Mac
  python3 sim/collect_results.py --check OUT
      checks that every file is still there and has not changed. Use it after copying to another drive.

It picks files by name only and never judges a result. Full runs are copied for:
  - every layout in the tables of the newest study report, and every unsteady layout it says still matters
  - if there is no report, every layout that has a finer grid, taller tank or half step run
Every other layout is still in 2_all_layouts, without its full history.
"""
import csv, hashlib, os, re, shutil, subprocess, sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
from merge_runs import read

GUIDE = """0_start_here            two tables to open in Excel or Google Sheets and sort:
                          every_layout.csv  every layout that was run, one line each
                          full_runs.csv     where each full run is saved, and what the report uses it for
1_reports               the report study.jl wrote for each number of harvesters, and the error size
2_all_layouts           one line for every layout that was run: total power, steady or not, power at each position
3_full_runs             every time step (lift, displacement, velocity, voltage, power) for the layouts in the reports
4_optimizer_replay      the optimizer replayed on the saved maps
5_code_and_notes        the code, the notebook, the AI log, and which computer each layout came from
6_earlier_tests         circle tests, Runs A and B, two-circle tests, tank and grid tests, speed scan.
                        These used other settings, so don't mix them with folders 1 to 3
contents.csv            every file, its size, its checksum and where it was copied from

normal = 16 cells per diameter, 56D tank    finer_grid = 32 cells    taller_tank = 112D    half_step = half the time step
to_t1200 = allowed to run to t = 1200 instead of 600
steady = false means the layout must not be ranked
rerun = yes means it was run again to t = 1200, so use its to_t1200 line instead
"""
KINDS = {'': 'normal', '_D32': 'finer_grid', '_dt0.5': 'half_step', '_height112D': 'taller_tank'}


def sha(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        while block := f.read(1 << 20):
            h.update(block)
    return h.hexdigest()


class Folder:
    def __init__(self, out):
        self.out, self.new, self.same = Path(out), 0, 0
        self.out.mkdir(parents=True, exist_ok=True)
        self.list = self.out / 'contents.csv'
        self.known = {}
        if self.list.exists():
            with self.list.open(newline='') as f:
                self.known = {r['file']: r for r in csv.DictReader(f)}

    def copy(self, source, name):
        source, target = Path(source), self.out / name
        if 'SEALED' in str(source).upper():
            return
        if target.exists():
            old, now = target.read_bytes(), source.read_bytes()
            if old == now:
                self.same += 1
                return
            # notes and code are the newest version, and a table may only grow. Anything else must never change
            if not (name.startswith('5_') or (name.startswith('2_') and now.startswith(old))):
                sys.exit(f'{target} is already there and is different from {source}. Nothing was replaced.')
        target.parent.mkdir(parents=True, exist_ok=True)
        part = target.with_name(target.name + '.part')
        shutil.copyfile(source, part)
        os.replace(part, target)
        self.known[name] = dict(file=name, bytes=target.stat().st_size, sha256=sha(target), copied_from=str(source))
        self.new += 1

    def copy_tree(self, source, name):
        for f in sorted(Path(source).rglob('*')):
            if f.is_file() and not f.name.startswith('.') and '__pycache__' not in f.parts:
                self.copy(f, f'{name}/{f.relative_to(source).as_posix()}')

    def table(self, name, head, rows):
        target = self.out / name
        target.parent.mkdir(exist_ok=True)
        with target.open('w', newline='') as f:
            csv.writer(f).writerows([head, *rows])
        self.known[name] = dict(file=name, bytes=target.stat().st_size, sha256=sha(target), copied_from='made by collect_results.py')

    def finish(self):
        (self.out / 'WHAT_IS_HERE.txt').write_text(GUIDE)
        make_index(self)
        part = self.out / 'contents.csv.part'
        with part.open('w', newline='') as f:
            w = csv.DictWriter(f, ['file', 'bytes', 'sha256', 'copied_from'])
            w.writeheader()
            w.writerows(self.known[k] for k in sorted(self.known))
        os.replace(part, self.list)
        total = sum(int(r['bytes']) for r in self.known.values())
        print(f'Copied {self.new} files, {self.same} were there already. {self.out} now has {len(self.known)} files, {total / 1e9:.2f} GB')


def kind(sweep, n):
    m = re.fullmatch(rf'rise_sweep_n{n}_U4\.752(_D32)?(_dt0\.5)?_height(56|112)D(_tmax1200)?', sweep.name)
    if not m:
        return None
    options = (m[1] or '') + (m[2] or '') + ('_height112D' if m[3] == '112' else '')
    return KINDS[options] + ('_to_t1200' if m[4] else '') if options in KINDS else None


def in_report(report, layouts):
    """the layouts named in the report's tables, and the unsteady ones it says still matter"""
    text = report.read_text().split('\n## Unsteady layouts')[0]
    cells = {c.strip() for line in text.splitlines() if line.startswith('|') for c in line.split('|')}
    cells |= set(re.findall(r'^- UNSTEADY and still matters: ([\d. ]+),', text, re.M))
    return cells & layouts


def add_rows(box, n, root):
    root = Path(root)
    sweeps = {kind(s, n): read(s, n) for s in sorted(root.glob(f'rise_sweep_n{n}_*')) if kind(s, n) and (s / 'summary.csv').exists()}
    if 'normal' not in sweeps:
        sys.exit(f'No main runs for {n} harvesters in {root}')
    everything = set().union(*sweeps.values())
    study = root / f'study_n{n}_U4.752_height56D'
    reports = sorted(study.glob('report_*.md'))
    if reports:
        box.copy(reports[-1], f'1_reports/n{n}_{reports[-1].name}')
        chosen = in_report(reports[-1], everything)
    else:
        chosen = set().union(*(set(v) for k, v in sweeps.items() if not k.startswith('normal')))
        print(f'{n} harvesters: no report, so the full runs are the layouts that have checks')
    if n == 3 and (study / 'error_size.csv').exists():
        box.copy(study / 'error_size.csv', '1_reports/error_size.csv')
    for name, found in sweeps.items():
        sweep = next(s for s in root.glob(f'rise_sweep_n{n}_*') if kind(s, n) == name)
        box.copy(sweep / 'summary.csv', f'2_all_layouts/n{n}/{name}.csv')
        for gaps in sorted(chosen & set(found)):
            box.copy_tree(found[gaps][1], f'3_full_runs/n{n}/{gaps.replace(" ", "-")}/{name}')
    for d in sorted(root.glob(f'optimizer_replay_n{n}_*')):
        box.copy_tree(d, f'4_optimizer_replay/{d.name}')
    for name in ('added.csv', 'sources.csv', 'duplicates.csv'):
        if (root / name).exists():
            box.copy(root / name, f'5_code_and_notes/where_runs_came_from/{root.name}_{name}')
    print(f'{n} harvesters: {len(sweeps["normal"])} layouts in the table, full runs for {len(chosen)}: ' + ', '.join(sorted(chosen)))


def add_mac(box):
    for f in ('project_notebook.md', 'ai_log.md', 'README.md', 'CLAUDE.md'):
        box.copy(f, f'5_code_and_notes/{f}')
    box.copy_tree('sim', '5_code_and_notes/sim')
    for d in sorted(Path('runs').glob('2026-12-2[1-3]_rise_*')):
        box.copy_tree(d, f'6_earlier_tests/single_runs/{d.name}')
    for d in sorted(Path('final_runs').glob('2026-*_row-single_*_height56.0D')):
        box.copy_tree(d, '3_full_runs/one_harvester_alone')
    for s in sorted(Path('final_runs').glob('rise_sweep_n[23]_*/summary.csv')):
        box.copy(s, f'6_earlier_tests/tank_and_grid_tests/{s.parent.name}.csv')
    box.copy_tree('final_runs/study_n3_U4.752', '6_earlier_tests/tank_and_grid_tests/study_n3_U4.752_16D_tank')
    for s in sorted(Path('speed_scan').glob('*/summary.csv')):
        box.copy(s, f'6_earlier_tests/speed_scan/{s.parent.name}.csv')
    for d in [*sorted((Path.home() / 'pc_runs').glob('optimizer_replay_n2_*')), *sorted(Path('final_runs').glob('optimizer_replay_n*'))]:
        box.copy_tree(d, f'4_optimizer_replay/{d.name}')


def roles(report):
    """gaps -> what the report calls that layout, in the report's own words"""
    found, part = {}, ''
    for line in report.read_text().split('\n## Unsteady layouts')[0].splitlines():
        c = [x.strip() for x in line.strip('|').split('|')]
        if line.startswith('## '):
            part = line[3:]
        elif line.startswith('| ') and part == 'Layouts':
            found.setdefault(c[1], []).append(c[0])
        elif line.startswith('| ') and part.startswith('How the error size'):
            found.setdefault(c[1], []).append('error size test: ' + c[0])
        elif line.startswith('| ') and part == 'Rechecks':
            found.setdefault(c[0], []).append('rechecked')
        elif m := re.match(r'- UNSTEADY and still matters: ([\d. ]+), (.*)\.$', line):
            found.setdefault(m[1], []).append('unsteady, still matters: ' + m[2])
    return found


def make_index(box):
    """two tables made only from the copied files. Nothing is ranked"""
    layouts, runs = [], []
    for folder in sorted((box.out / '2_all_layouts').glob('n[2-8]')):
        n = int(folder.name[1:])
        reports = sorted((box.out / '1_reports').glob(f'n{n}_report_*.md'))
        role = roles(reports[-1]) if reports else {}
        tables = {}
        for f in sorted(folder.glob('[a-z]*.csv')):
            with f.open(newline='') as g:
                tables[f.stem] = list(csv.DictReader(g))
        for name, rows in tables.items():
            longer = {r['gaps'] for r in tables.get(name + '_to_t1200', [])}
            for r in rows:
                gaps, power = [float(x) for x in r['gaps'].split()], r['power'].split()
                where = f'3_full_runs/n{n}/{r["gaps"].replace(" ", "-")}/{name}'
                saved = (box.out / where).is_dir()
                layouts.append([n, r['gaps'], 'even' if len(set(gaps)) == 1 else 'irregular', round(sum(gaps), 2), name, r['steady'],
                                'yes' if r['gaps'] in longer else 'no', r['total_power'], float(r['total_power']) / n,
                                *gaps, *[''] * (7 - len(gaps)), *power, *[''] * (8 - n), where if saved else ''])
                if saved:
                    runs.append([n, r['gaps'], name, r['steady'], r['total_power'], '; '.join(role.get(r['gaps'], [])), where])
    order = [k + end for k in ('normal', 'finer_grid', 'taller_tank', 'half_step') for end in ('', '_to_t1200')]
    size = lambda gaps: [float(x) for x in gaps.split()]
    layouts.sort(key=lambda r: (r[0], order.index(r[4]), size(r[1])))
    runs.sort(key=lambda r: (r[0], size(r[1]), order.index(r[2])))
    alone = box.out / '3_full_runs/one_harvester_alone'
    for f in sorted(alone.rglob('summary.csv')):
        with f.open(newline='') as g:
            s = {r[0]: r[1] for r in csv.reader(g)}
        where = f.parent.relative_to(box.out).as_posix()
        layouts.insert(0, [1, '', 'one harvester', 0, 'normal', s['steady'], 'no', s['total_power'], s['total_power'], *[''] * 7, s['power_1'], *[''] * 7, where])
        runs.insert(0, [1, '', 'normal', s['steady'], s['total_power'], '', where])
    box.table('0_start_here/every_layout.csv', ['harvesters', 'gaps', 'type', 'total_length_D', 'run', 'steady', 'rerun', 'total_power', 'power_per_harvester',
              *[f'gap_{i}' for i in range(1, 8)], *[f'power_{i}' for i in range(1, 9)], 'full_run_folder'], layouts)
    box.table('0_start_here/full_runs.csv', ['harvesters', 'gaps', 'run', 'steady', 'total_power', 'in_the_report', 'folder'], runs)


def check(out):
    bad = 0
    with (Path(out) / 'contents.csv').open(newline='') as f:
        rows = list(csv.DictReader(f))
    for r in rows:
        f = Path(out) / r['file']
        if not f.is_file() or sha(f) != r['sha256']:
            print('MISSING OR CHANGED:', r['file'])
            bad += 1
    print(f'{len(rows) - bad} of {len(rows)} files are correct')
    sys.exit(1 if bad else 0)


def main(args):
    if len(args) == 2 and args[0] == '--check':
        check(args[1])
    if len(args) < 2 or any(a != 'mac' and not re.fullmatch(r'[2-8](,[2-8])*=.+', a) for a in args[1:]):
        sys.exit(__doc__)
    box = Folder(args[0])
    for a in args[1:]:
        if a == 'mac':
            add_mac(box)
            continue
        numbers, root = a.split('=', 1)
        for n in numbers.split(','):
            add_rows(box, int(n), root)
        code = subprocess.run('git log -1 --oneline; git status --short; git diff', shell=True, capture_output=True, text=True).stdout
        if not Path(root).is_absolute() and code:                    # the runs are in this repo, so this is the code that made them
            note = box.out / '5_code_and_notes' / f'code_version_{re.sub("[^0-9]", "", numbers)}.txt'
            note.parent.mkdir(parents=True, exist_ok=True)
            note.write_text(code)
    box.finish()


if __name__ == '__main__':
    main(sys.argv[1:])
# end AI-written
