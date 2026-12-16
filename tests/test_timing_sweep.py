"""Exercise the timing runner without claiming a Vivado timing result."""
import contextlib
import importlib.util
import io
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('timing_sweep', ROOT / 'synth/timing_sweep.py')
timing = importlib.util.module_from_spec(spec)
spec.loader.exec_module(timing)


class TimingRunnerTest(unittest.TestCase):
    def test_missing_vivado_is_not_reported_as_frequency(self):
        output = io.StringIO()
        with patch.object(timing.shutil, 'which', return_value=None), contextlib.redirect_stderr(output):
            self.assertEqual(timing.main([]), 2)
        self.assertIn('Vivado не найден', output.getvalue())
        self.assertIn('Fmax не определены', output.getvalue())

    def test_rejects_stale_rom_image(self):
        with tempfile.TemporaryDirectory() as directory:
            rom = Path(directory) / 'rom.hex'
            rom.write_text('00000000\n', encoding='ascii')
            with self.assertRaisesRegex(RuntimeError, 'не соответствует'):
                timing.verify_images(rom, ROOT / 'sim_build/pong.ram.hex')

    def test_search_records_only_successful_routed_periods(self):
        with tempfile.TemporaryDirectory() as directory:
            directory = Path(directory)
            fake = directory / 'fake_vivado'
            fake.write_text('''#!/usr/bin/env python3
import pathlib, sys
args = sys.argv[sys.argv.index("-tclargs") + 1:]
period, part, out = float(args[0]), args[1], pathlib.Path(args[2])
for name in ("report_route_status.rpt", "report_utilization.rpt", "report_timing_summary.rpt", "critical_setup_path.rpt", "critical_hold_path.rpt", "check_timing.rpt", "report_clocks.rpt", "io_scope.txt", "routed.dcp"):
    (out / name).write_text("mock report; not a Vivado result")
(out / "result.txt").write_text(f"period_ns={args[0]}\\npart={part}\\nvivado_version=mock\\nroute_complete=1\\nno_clock=0\\nunconstrained_internal_endpoints=0\\nregister_clock_pins=1\\nwns_ns={period-8}\\nwhs_ns=0.1\\n")
''', encoding='utf-8')
            fake.chmod(0o755)
            with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
                result = timing.main(['--vivado', str(fake), '--period-ns', '10', '--output', str(directory / 'out')])
            self.assertEqual(result, 0)
            summary = json.loads(next((directory / 'out').glob('run_*/summary.json')).read_text())
            self.assertEqual(summary['shortest_verified']['period_ns'], '8.0')
            self.assertEqual(summary['frequency_mhz'], '125.000')
            self.assertTrue(any(not trial['passed'] for trial in summary['trials']))
            self.assertTrue(all(trial['vivado_version'] == 'mock' for trial in summary['trials']))

    def test_incomplete_route_never_produces_a_frequency(self):
        with tempfile.TemporaryDirectory() as directory:
            directory = Path(directory)
            fake = directory / 'fake_vivado_incomplete'
            fake.write_text('#!/bin/sh\nexit 0\n', encoding='utf-8')
            fake.chmod(0o755)
            errors = io.StringIO()
            with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(errors):
                result = timing.main(['--vivado', str(fake), '--output', str(directory / 'out')])
            self.assertEqual(result, 1)
            self.assertIn('частота не определена', errors.getvalue())
            self.assertEqual(list((directory / 'out').glob('run_*/summary.json')), [])


if __name__ == '__main__':
    unittest.main()
