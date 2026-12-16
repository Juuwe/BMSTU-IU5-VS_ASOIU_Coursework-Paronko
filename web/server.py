#!/usr/bin/env python3
"""Local HTTP interface to a real Icarus Verilog simulation."""
import argparse
import atexit
import importlib.util
import json
import subprocess
import tempfile
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlparse

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('assembler', ROOT / 'asm/assembler.py')
assembler = importlib.util.module_from_spec(spec)
spec.loader.exec_module(assembler)

class Simulator:
    def __init__(self):
        self.lock = threading.RLock()
        self.tmp = tempfile.TemporaryDirectory(prefix='vsasoiu-web-')
        self.path = Path(self.tmp.name)
        self.process = None
        self.mode = None
        cmd = ['iverilog', '-g2012', '-s', 'sim_tb', '-o', str(self.path / 'sim.vvp'), str(ROOT / 'web/sim_tb.v')]
        cmd += [str(p) for p in sorted((ROOT / 'rtl').glob('*.v'))]
        subprocess.run(cmd, check=True, cwd=ROOT, capture_output=True, text=True, timeout=30)

    def close(self):
        with self.lock:
            if self.process:
                self.process.kill()
                self.process.wait()
                self.process.stdin.close()
                self.process.stdout.close()
                self.process = None

    def start(self, mode, values=None, source=None):
        with self.lock:
            if mode not in ('pong', 'bcd', 'array', 'custom'):
                raise ValueError('Неизвестный режим')
            if mode == 'custom':
                if not isinstance(source, str) or len(source) > 40000:
                    raise ValueError('Исходный текст должен быть не длиннее 40000 символов')
                images = assembler.assemble(source)
            else:
                path = ROOT / ('programs/task3.asm' if mode == 'array' else f'programs/{mode}.asm')
                images = assembler.assemble(path.read_text(encoding='utf-8'))
            if mode == 'array':
                if not isinstance(values, list) or len(values) > 255 or any(type(x) is not int or not 0 <= x <= 65535 for x in values):
                    raise ValueError('Массив: до 255 целых чисел в диапазоне 0–65535')
                images['data'] = {i: x for i, x in enumerate(values)}
                images['data'][255] = len(values)
            rom, ram = self.path / 'rom.hex', self.path / 'ram.hex'
            assembler.write_image(rom, images['text'], 32, 'hex')
            assembler.write_image(ram, images['data'], 16, 'hex')
            self.close()
            self.process = subprocess.Popen(['vvp', str(self.path / 'sim.vvp'), f'+ROM={rom}', f'+RAM={ram}'], cwd=ROOT, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, bufsize=1)
            ready = self.process.stdout.readline().strip()
            if ready != 'READY':
                self.close(); raise ValueError('Симулятор не запустился: ' + ready)
            self.mode = mode
            return self.step(0, 0, 0)

    def step(self, cycles, pong, bcd, until_frame=False):
        with self.lock:
            if self.process is None or self.process.poll() is not None: raise ValueError('Сначала запустите симуляцию')
            if type(cycles) is not int or not 0 <= cycles <= 20000 or type(pong) is not int or not 0 <= pong <= 15 or type(bcd) is not int or not 0 <= bcd <= 3:
                raise ValueError('Некорректные параметры симуляции')
            ticks = -cycles if until_frame else cycles
            self.process.stdin.write(f'{ticks} {pong} {bcd}\n'); self.process.stdin.flush()
            line = self.process.stdout.readline()
            if not line.startswith('{'): raise ValueError('Ошибка симулятора: ' + line.strip())
            try: result = json.loads(line)
            except json.JSONDecodeError as exc: raise ValueError('Неопределённое состояние симулятора') from exc
            result['mode'] = self.mode
            return result

    def instruction(self, pong, bcd):
        with self.lock:
            for _ in range(32):
                result = self.step(1, pong, bcd)
                if result['fsm'] in (0, 25): return result
            raise ValueError('Команда не завершилась за 32 такта')

simulator = None

class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        pass

    def send(self, code, body, content_type='application/json; charset=utf-8'):
        if isinstance(body, str): body = body.encode('utf-8')
        self.send_response(code)
        self.send_header('Content-Type', content_type)
        self.send_header('Content-Length', str(len(body)))
        self.send_header('Cache-Control', 'no-store')
        self.send_header('X-Content-Type-Options', 'nosniff')
        self.end_headers(); self.wfile.write(body)

    def do_GET(self):
        paths = {'/': ('web/index.html', 'text/html; charset=utf-8'), '/app.js': ('web/app.js', 'text/javascript; charset=utf-8'), '/pong-input.js': ('web/pong-input.js', 'text/javascript; charset=utf-8'), '/style.css': ('web/style.css', 'text/css; charset=utf-8'), '/schema.png': ('report/rtl-schema.png', 'image/png'), '/schema.drawio': ('report/rtl-schema.drawio', 'application/xml; charset=utf-8')}
        path = urlparse(self.path).path
        if path not in paths: return self.send(404, 'Not found', 'text/plain')
        file, content_type = paths[path]
        self.send(200, (ROOT / file).read_bytes(), content_type)

    def do_POST(self):
        origin = self.headers.get('Origin')
        if origin and urlparse(origin).netloc != self.headers.get('Host'):
            return self.send(403, '{"error":"Недопустимый источник"}')
        try:
            size = int(self.headers.get('Content-Length', '0'))
            if size < 0 or size > 60000: raise ValueError('Слишком большой запрос')
            body = json.loads(self.rfile.read(size))
            if not isinstance(body, dict): raise ValueError('Ожидается объект JSON')
            path = urlparse(self.path).path
            if path == '/api/start':
                result = simulator.start(body.get('mode'), body.get('values'), body.get('source'))
            elif path == '/api/step':
                result = simulator.step(body.get('cycles', 1), body.get('pong', 0), body.get('bcd', 0))
            elif path == '/api/frame':
                result = simulator.step(900, body.get('pong', 0), 0, until_frame=True)
            elif path == '/api/instruction':
                result = simulator.instruction(body.get('pong', 0), body.get('bcd', 0))
            elif path == '/api/assemble':
                source = body.get('source')
                if not isinstance(source, str) or len(source) > 40000: raise ValueError('Некорректный исходный текст')
                image = assembler.assemble(source)
                result = {k: [{'addr': addr, 'word': f'{word:08X}' if k == 'text' else f'{word:04X}'} for addr, word in sorted(image[k].items())] for k in ('text', 'data')}
            else: return self.send(404, '{"error":"Не найдено"}')
            self.send(200, json.dumps(result, ensure_ascii=False))
        except (ValueError, KeyError, BrokenPipeError, OSError, json.JSONDecodeError) as exc:
            self.send(400, json.dumps({'error': str(exc)}, ensure_ascii=False))

if __name__ == '__main__':
    parser = argparse.ArgumentParser(description='Локальный интерфейс демонстрации SoC')
    parser.add_argument('--port', type=int, default=8000)
    args = parser.parse_args()
    try:
        simulator = Simulator()
        atexit.register(simulator.close)
        http = ThreadingHTTPServer(('127.0.0.1', args.port), Handler)
        print(f'Откройте http://127.0.0.1:{args.port}', flush=True)
        http.serve_forever()
    except KeyboardInterrupt:
        pass
    except (OSError, subprocess.SubprocessError) as exc:
        print(f'Ошибка запуска: {exc}')
        raise SystemExit(1)
    finally:
        if simulator: simulator.close()
