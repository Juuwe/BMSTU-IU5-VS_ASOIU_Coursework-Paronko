import importlib.util
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('assembler', ROOT / 'asm/assembler.py')
a = importlib.util.module_from_spec(spec)
spec.loader.exec_module(a)

class AssemblerTest(unittest.TestCase):
    def test_instruction_encodings(self):
        cases = {
            'HALT': 0x00000000, 'NOP': 0x98000000,
            'ADD R1, R2, R3': 0x094c0000, 'SUB R1, R2, R3': 0x114c0000,
            'AND R1, R2, R3': 0x194c0000, 'OR R1, R2, R3': 0x214c0000,
            'XOR R1, R2, R3': 0x294c0000, 'NOT R1, R2': 0x31400000,
            'LOAD R1, -1(R2)': 0x3940ffff, 'STORE R1, 0xF000(R2)': 0x4140f000,
            'JUMP 1023': 0x480003ff, 'BEQ 2': 0x50000002, 'BNE 2': 0x58000002,
            'CMP R2, R3': 0x604c0000, 'ADDI R1, R2, 1': 0x69400001,
            'SUBI R1, R2, 1': 0x71400001, 'ANDI R1, R2, 1': 0x79400001,
            'ORI R1, R2, 1': 0x81400001, 'XORI R1, R2, 1': 0x89400001,
            'CMPI R2, 1': 0x90400001,
            'MOV R1, R2': 0x09400000, 'LI R1, -1': 0x6900ffff,
            'COLLISION_CHK R1, R2, R3': 0xf94c0000,
        }
        for source, expected in cases.items():
            with self.subTest(source=source):
                self.assertEqual(a.assemble(source)['text'][0], expected)

    def test_labels_sections_and_formats(self):
        images = a.assemble('.equ X, 3\n.text\nJUMP later\n.org X\nlater: BNE later\n.data\n.org 2\n.word -1, later + 1\n')
        self.assertEqual(images['text'], {0: 0x48000003, 3: 0x58000003})
        self.assertEqual(images['data'], {2: 65535, 3: 4})
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / 'rom'
            a.write_image(path, images['text'], 32, 'bin')
            self.assertEqual(path.read_text().splitlines()[0], '01001000000000000000000000000011')
            self.assertEqual(len(path.read_text().splitlines()), 1024)

    def test_rejects_invalid_sources(self):
        for source in ('ADD R8, R0, R0', 'JUMP 1024', 'ADDI R1,R0,65536',
                       'JUMP missing', 'HALT 1', '.org 1023\nNOP\nNOP',
                       'x: NOP\nx: HALT', '.org 1\nNOP\n.org 1\nHALT',
                       '.data\nNOP', '.word 1', '.equ x, 1/0', 'COLLISION_CHK R1,R2'):
            with self.subTest(source=source), self.assertRaisesRegex(a.AssemblyError, 'строка'):
                a.assemble(source)

    def test_task3_matches_manual_reference(self):
        image = a.assemble((ROOT / 'programs/task3.asm').read_text())['text']
        reference = [int(x, 16) for x in (ROOT / 'programs/task3.hex').read_text().splitlines()]
        self.assertEqual([image.get(i, 0) for i in range(len(reference))], reference)

if __name__ == '__main__':
    unittest.main()
