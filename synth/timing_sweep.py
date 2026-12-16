#!/usr/bin/env python3
"""Run independent Vivado synth/place/route trials and record observed timing."""
import argparse
import hashlib
import importlib.util
import json
import math
import shutil
import subprocess
import sys
import tempfile
from decimal import Decimal, InvalidOperation, ROUND_FLOOR
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
REPORTS = ('report_route_status.rpt', 'report_utilization.rpt',
           'report_timing_summary.rpt', 'critical_setup_path.rpt',
           'critical_hold_path.rpt', 'check_timing.rpt', 'report_clocks.rpt',
           'io_scope.txt', 'routed.dcp', 'result.txt')


def positive_decimal(value):
    try:
        number = Decimal(value)
        if not number.is_finite() or number <= 0:
            raise ValueError
        return number
    except (InvalidOperation, ValueError):
        raise argparse.ArgumentTypeError('ожидается положительное конечное число')


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def verify_images(rom, ram):
    spec = importlib.util.spec_from_file_location('timing_assembler', ROOT / 'asm/assembler.py')
    assembler = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(assembler)
    images = assembler.assemble((ROOT / 'programs/pong.asm').read_text(encoding='utf-8'))
    for path, section, width in ((rom, 'text', 8), (ram, 'data', 4)):
        expected = [f'{images[section].get(i, 0):0{width}x}' for i in range(1024)]
        actual = path.read_text(encoding='ascii').splitlines()
        if [line.lower() for line in actual] != expected:
            raise RuntimeError(f'{path} не соответствует текущей прошивке Pong; пересоберите образы')


def run_trial(executable, period, part, folder, rom, ram):
    target = folder / ('period_' + format(period, 'f').replace('.', 'p') + '_ns')
    target.mkdir()
    command = [executable, '-mode', 'batch', '-nojournal', '-nolog', '-notrace',
               '-source', str(ROOT / 'synth/vivado_timing.tcl'), '-tclargs',
               format(period, 'f'), part, str(target), str(rom), str(ram)]
    print(f'Vivado: период {period} нс; отчёты: {target}', flush=True)
    with (target / 'vivado.log').open('w', encoding='utf-8') as log:
        proc = subprocess.run(command, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT, check=False)
    if proc.returncode != 0:
        raise RuntimeError(f'Vivado завершился с кодом {proc.returncode}; см. {target / "vivado.log"}')
    missing = [name for name in REPORTS if not (target / name).is_file()]
    if missing:
        raise RuntimeError(f'Нет результатов трассировки: {", ".join(missing)}; см. {target}')
    metadata = dict(line.split('=', 1) for line in (target / 'result.txt').read_text(encoding='utf-8').splitlines() if '=' in line)
    try:
        wns = float(metadata['wns_ns'])
        whs = float(metadata['whs_ns'])
        valid = (Decimal(metadata['period_ns']) == period and metadata['part'].lower() == part.lower()
                 and metadata['vivado_version'].strip() and metadata['route_complete'] == '1'
                 and metadata['no_clock'] == '0' and metadata['unconstrained_internal_endpoints'] == '0'
                 and int(metadata['register_clock_pins']) > 0 and math.isfinite(wns) and math.isfinite(whs))
    except (KeyError, ValueError, InvalidOperation) as exc:
        raise RuntimeError(f'Неполные результаты в {target / "result.txt"}') from exc
    if not valid:
        raise RuntimeError(f'Результат не подтверждает корректный завершённый прогон: {target}')
    passed = wns >= 0 and whs >= 0
    print(f'  WNS={wns:.3f} нс, WHS={whs:.3f} нс — {"PASS" if passed else "FAIL"}', flush=True)
    return {'period_ns': format(period, 'f'), 'wns_ns': wns, 'whs_ns': whs,
            'passed': passed, 'directory': str(target), 'vivado_version': metadata['vivado_version']}


def main(argv=None):
    parser = argparse.ArgumentParser(description='Vivado post-route timing для Pong SoC')
    parser.add_argument('--vivado', default='vivado')
    parser.add_argument('--part', default='xc7a100tcsg324-1')
    parser.add_argument('--period-ns', type=positive_decimal, default=Decimal('20'))
    parser.add_argument('--resolution-ns', type=positive_decimal, default=Decimal('0.1'))
    parser.add_argument('--min-period-ns', type=positive_decimal, default=Decimal('1'))
    parser.add_argument('--output', type=Path, default=ROOT / 'sim_build/timing')
    args = parser.parse_args(argv)
    if args.min_period_ns > args.period_ns:
        parser.error('минимальный период не может превышать начальный')
    executable = shutil.which(args.vivado)
    if executable is None:
        print(f'Ошибка: Vivado не найден ({args.vivado}); трассировка и Fmax не определены.', file=sys.stderr)
        return 2
    rom = (ROOT / 'sim_build/pong.hex').resolve()
    ram = (ROOT / 'sim_build/pong.ram.hex').resolve()
    if not rom.is_file() or not ram.is_file():
        print('Ошибка: отсутствуют образы Pong; используйте make timing.', file=sys.stderr)
        return 2
    try:
        verify_images(rom, ram)
    except (RuntimeError, ValueError, OSError) as exc:
        print(f'Ошибка: {exc}. Трассировка и Fmax не определены.', file=sys.stderr)
        return 2
    args.output.mkdir(parents=True, exist_ok=True)
    folder = Path(tempfile.mkdtemp(prefix='run_', dir=args.output.resolve()))
    trials = []
    try:
        first = run_trial(executable, args.period_ns, args.part, folder, rom, ram)
        trials.append(first)
        best = first if first['passed'] else None
        if best:
            good = args.period_ns
            bad = None
            while good > args.min_period_ns:
                candidate = max(args.min_period_ns, (good * Decimal('0.8') / args.resolution_ns).to_integral_value(rounding=ROUND_FLOOR) * args.resolution_ns)
                if candidate >= good:
                    candidate = max(args.min_period_ns, good - args.resolution_ns)
                trial = run_trial(executable, candidate, args.part, folder, rom, ram)
                trials.append(trial)
                if not trial['passed']:
                    bad = candidate
                    break
                good, best = candidate, trial
            while bad is not None and good - bad > args.resolution_ns:
                candidate = ((bad + good) / (2 * args.resolution_ns)).to_integral_value(rounding=ROUND_FLOOR) * args.resolution_ns
                if candidate <= bad or candidate >= good:
                    break
                trial = run_trial(executable, candidate, args.part, folder, rom, ram)
                trials.append(trial)
                if trial['passed']:
                    good, best = candidate, trial
                else:
                    bad = candidate
        result = {'part': args.part, 'initial_period_ns': format(args.period_ns, 'f'),
                  'resolution_ns': format(args.resolution_ns, 'f'),
                  'rom_sha256': sha256(rom), 'ram_sha256': sha256(ram), 'trials': trials,
                  'shortest_verified': best}
        if best:
            result['frequency_mhz'] = format(Decimal(1000) / Decimal(best['period_ns']), '.3f')
        (folder / 'summary.json').write_text(json.dumps(result, indent=2, ensure_ascii=False) + '\n', encoding='utf-8')
        if best:
            print(f'Кратчайший проверенный период: {best["period_ns"]} нс; '
                  f'1000 / период = {result["frequency_mhz"]} МГц; '
                  f'WNS={best["wns_ns"]:.3f} нс, WHS={best["whs_ns"]:.3f} нс; '
                  f'Vivado {best["vivado_version"]}; {args.part}')
            print(f'Результаты: {folder}')
            return 0
        print(f'Начальный период не прошёл setup/hold; более короткие не запускались. Отчёты: {folder}', file=sys.stderr)
        return 1
    except (RuntimeError, OSError) as exc:
        print(f'Ошибка: {exc}. Поиск не завершён; частота не определена. Отчёты: {folder}', file=sys.stderr)
        return 1

if __name__ == '__main__':
    raise SystemExit(main())
