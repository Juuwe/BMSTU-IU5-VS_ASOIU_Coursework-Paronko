"""Integration checks for the browser bridge against the Verilog simulator."""
import importlib.util
import shutil
import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('web_server', ROOT / 'web/server.py')
server = importlib.util.module_from_spec(spec)
spec.loader.exec_module(server)

class WebSimulationTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.sim = server.Simulator()

    @classmethod
    def tearDownClass(cls):
        cls.sim.close()
        cls.sim.tmp.cleanup()

    def test_array_runs_on_soc(self):
        self.sim.start('array', [1, 1, 2, 2, 2, 5])
        result = self.sim.step(20000, 0, 0)
        self.assertEqual(result['ram'][:6], [1, 0, 2, 0, 0, 5])
        self.assertEqual(result['halt'], 1)

    def test_bcd_button(self):
        self.sim.start('bcd')
        self.sim.step(700, 0, 1)
        self.assertEqual(self.sim.step(700, 0, 0)['bcd'], 1)

    def test_pong_video_and_custom_step(self):
        self.sim.start('pong')
        result = self.sim.step(20000, 0, 0)
        self.assertTrue(any(result['frame_rows']))
        self.sim.start('custom', source='.text\nLI R1, 5\nHALT')
        result = self.sim.instruction(0, 0)
        self.assertEqual(result['regs'][1], 5)
        self.assertEqual(result['cycles'], 4)
        self.assertEqual(result['fsm'], 0)

    def test_pong_frame_survives_video_clear(self):
        self.sim.start('pong')
        for _ in range(250):
            result = self.sim.step(50, 0, 0)
            if any(result['frame_rows']) and not any(result['rows']):
                break
        else:
            self.fail('Не удалось наблюдать сохранённый кадр при очистке видеопамяти')

    def test_pong_button_read_acknowledgement(self):
        state = self.sim.start('pong')
        state = self.sim.step(4000, 0, 0)
        for key, expected_row in ((1, 2), (2, 3)):
            previous_reads = state['pong_reads']
            for _ in range(20):
                state = self.sim.step(900, key, 0)
                if state['pong_reads'] > previous_reads:
                    break
            else:
                self.fail('Процессор не прочитал кнопку')
            state = self.sim.step(900, 0, 0)
            self.assertTrue(state['frame_rows'][expected_row] & 1)

    def test_pong_miss_is_displayed_before_score_for_both_sides(self):
        # Один запрос браузера не должен пропускать готовый кадр.
        for key, expected_score, expected_center in ((1, 0x100, 0x88), (8, 1, 0x09)):
            with self.subTest(button=key):
                state = self.sim.start('pong')
                pending = True
                previous = None
                for _ in range(150):
                    reads = state['pong_reads']
                    next_state = self.sim.step(900, key if pending else 0, 0, until_frame=True)
                    if next_state['pong_reads'] > reads:
                        pending = False
                    self.assertLessEqual(next_state['frame_number'] - state['frame_number'], 1)
                    if next_state['frame_number'] == state['frame_number']:
                        self.assertEqual(next_state['frame_score'], state['frame_score'])
                        self.assertEqual(next_state['frame_rows'], state['frame_rows'])
                    else:
                        if next_state['frame_score'] == expected_score:
                            self.assertIsNotNone(previous)
                            self.assertEqual(previous['frame_score'], 0)
                            self.assertEqual(previous['frame_rows'][3] & 0x81, 0x81)
                            self.assertEqual(next_state['frame_rows'][3], expected_center)
                            break
                        previous = next_state
                    state = next_state
                else:
                    self.fail('Гол не появился на экране')

    def test_paddles_respond_during_serve_pause(self):
        state = self.sim.start('pong')
        pending = True
        for _ in range(150):
            reads = state['pong_reads']
            state = self.sim.step(900, 1 if pending else 0, 0, until_frame=True)
            if state['pong_reads'] > reads:
                pending = False
            if state['frame_score'] == 0x100:
                break
        else:
            self.fail('Не удалось начать паузу после гола')
        self.assertEqual(state['paddles'][0], 2)
        reads = state['pong_reads']
        for _ in range(20):
            state = self.sim.step(900, 2, 0, until_frame=True)
            if state['pong_reads'] > reads:
                break
        else:
            self.fail('Кнопка не прочитана во время ожидания подачи')
        for _ in range(10):
            state = self.sim.step(900, 0, 0, until_frame=True)
            if state['paddles'][0] == 3:
                break
        self.assertEqual(state['paddles'][0], 3)
        self.assertTrue(state['frame_rows'][3] & 8, 'Мяч не остался в центре')

    def test_rejects_bad_array_and_steps(self):
        with self.assertRaises(ValueError):
            self.sim.start('array', [65536])
        with self.assertRaises(ValueError):
            self.sim.step(20001, 0, 0)

    @unittest.skipUnless(shutil.which('node'), 'Node.js не установлен')
    def test_browser_input_queue(self):
        subprocess.run(['node', str(ROOT / 'tests/test_pong_input.js')],
                       cwd=ROOT, check=True, capture_output=True, text=True, timeout=10)
