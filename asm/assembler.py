#!/usr/bin/env python3
"""Assembler for the project's 32-bit instruction set."""
import argparse
import ast
import operator
import re
import sys
from pathlib import Path

OPS = {'HALT': 0, 'ADD': 1, 'SUB': 2, 'AND': 3, 'OR': 4, 'XOR': 5,
       'NOT': 6, 'LOAD': 7, 'STORE': 8, 'JUMP': 9, 'BEQ': 10, 'BNE': 11,
       'CMP': 12, 'ADDI': 13, 'SUBI': 14, 'ANDI': 15, 'ORI': 16,
       'XORI': 17, 'CMPI': 18, 'NOP': 19, 'COLLISION_CHK': 31}
NAME = re.compile(r'^[A-Za-z_][A-Za-z0-9_]*$')

class AssemblyError(ValueError):
    pass

def expression(source, symbols):
    def evaluate(node):
        if isinstance(node, ast.Constant) and type(node.value) is int:
            return node.value
        if isinstance(node, ast.Name) and node.id in symbols:
            return symbols[node.id]
        if isinstance(node, ast.UnaryOp) and isinstance(node.op, (ast.UAdd, ast.USub)):
            value = evaluate(node.operand)
            return value if isinstance(node.op, ast.UAdd) else -value
        if isinstance(node, ast.BinOp) and isinstance(node.op, (ast.Add, ast.Sub)):
            return (operator.add if isinstance(node.op, ast.Add) else operator.sub)(evaluate(node.left), evaluate(node.right))
        if isinstance(node, ast.Name):
            raise AssemblyError(f'неизвестный символ {node.id}')
        raise AssemblyError('разрешены только числа, имена, + и -')
    try:
        return evaluate(ast.parse(source.strip(), mode='eval').body)
    except SyntaxError as exc:
        raise AssemblyError(f'некорректное выражение {source!r}') from exc

def reg(value):
    if not re.fullmatch(r'R[0-7]', value.strip(), re.IGNORECASE):
        raise AssemblyError(f'неверный регистр {value!r}')
    return int(value.strip()[1])

def number(source, symbols, lo, hi):
    value = expression(source, symbols)
    if not lo <= value <= hi:
        raise AssemblyError(f'значение {value} вне диапазона {lo}..{hi}')
    return value

def encode(mnemonic, args, symbols):
    op = mnemonic.upper()
    if op == 'MOV':
        if len(args) != 2: raise AssemblyError('MOV ожидает 2 операнда')
        op, args = 'ADD', [args[0], args[1], 'R0']
    elif op == 'LI':
        if len(args) != 2: raise AssemblyError('LI ожидает 2 операнда')
        op, args = 'ADDI', [args[0], 'R0', args[1]]
    if op not in OPS: raise AssemblyError(f'неизвестная инструкция {op}')
    base = OPS[op] << 27
    def arity(n):
        if len(args) != n or any(not x for x in args):
            raise AssemblyError(f'{op} ожидает {n} операндов')
    if op in ('HALT', 'NOP'):
        arity(0); return base
    if op in ('ADD', 'SUB', 'AND', 'OR', 'XOR', 'COLLISION_CHK'):
        arity(3); return base | reg(args[0]) << 24 | reg(args[1]) << 21 | reg(args[2]) << 18
    if op == 'NOT':
        arity(2); return base | reg(args[0]) << 24 | reg(args[1]) << 21
    if op == 'CMP':
        arity(2); return base | reg(args[0]) << 21 | reg(args[1]) << 18
    if op in ('JUMP', 'BEQ', 'BNE'):
        arity(1); return base | number(args[0], symbols, 0, 1023)
    if op in ('LOAD', 'STORE'):
        arity(2)
        match = re.fullmatch(r'(.+)\(\s*(R[0-7])\s*\)', args[1], re.IGNORECASE)
        if not match: raise AssemblyError('ожидается смещение(R0..R7)')
        return base | reg(args[0]) << 24 | reg(match[2]) << 21 | (number(match[1], symbols, -32768, 65535) & 0xffff)
    if op == 'CMPI':
        arity(2); return base | reg(args[0]) << 21 | (number(args[1], symbols, -32768, 65535) & 0xffff)
    arity(3)
    return base | reg(args[0]) << 24 | reg(args[1]) << 21 | (number(args[2], symbols, -32768, 65535) & 0xffff)

def assemble(source):
    symbols, locations = {}, {'text': 0, 'data': 0}
    section, entries = 'text', []
    for line_no, line in enumerate(source.splitlines(), 1):
        try:
            line = re.split(r'[;#]', line, maxsplit=1)[0].strip()
            if not line: continue
            if ':' in line:
                label, line = line.split(':', 1)
                label, line = label.strip(), line.strip()
                if not NAME.fullmatch(label): raise AssemblyError(f'неверная метка {label!r}')
                if label in symbols: raise AssemblyError(f'повторный символ {label}')
                symbols[label] = locations[section]
                if not line: continue
            parts = line.split(None, 1)
            command = parts[0].upper()
            args = [x.strip() for x in parts[1].split(',')] if len(parts) == 2 else []
            if command in ('.TEXT', '.DATA'):
                if args: raise AssemblyError(f'{command} не принимает операнды')
                section = command[1:].lower(); continue
            if command == '.EQU':
                if len(args) != 2 or not NAME.fullmatch(args[0]): raise AssemblyError('ожидается .equ имя, значение')
                if args[0] in symbols: raise AssemblyError(f'повторный символ {args[0]}')
                symbols[args[0]] = expression(args[1], symbols); continue
            if command == '.ORG':
                if len(args) != 1: raise AssemblyError('.org ожидает один адрес')
                locations[section] = number(args[0], symbols, 0, 1023); continue
            if command == '.WORD':
                if section != 'data' or not args or any(not x for x in args): raise AssemblyError('.word допустима только в .data и требует значения')
                for arg in args:
                    entries.append((line_no, section, locations[section], command, [arg])); locations[section] += 1
            else:
                if section != 'text': raise AssemblyError('инструкции допустимы только в .text')
                entries.append((line_no, section, locations[section], command, args)); locations[section] += 1
        except AssemblyError as exc:
            raise AssemblyError(f'строка {line_no}: {exc}') from exc
    images = {'text': {}, 'data': {}}
    for line_no, section, address, command, args in entries:
        try:
            if address >= 1024: raise AssemblyError('превышен размер памяти 1024 слова')
            if address in images[section]: raise AssemblyError(f'адрес {address} задан повторно')
            images[section][address] = (number(args[0], symbols, -32768, 65535) & 0xffff) if command == '.WORD' else encode(command, args, symbols)
        except AssemblyError as exc:
            raise AssemblyError(f'строка {line_no}: {exc}') from exc
    return images

def write_image(path, values, width, base):
    fmt = f'0{width // 4}x' if base == 'hex' else f'0{width}b'
    Path(path).write_text(''.join(format(values.get(i, 0), fmt) + '\n' for i in range(1024)), encoding='ascii')

def main():
    parser = argparse.ArgumentParser(description='Ассемблер для процессора проекта')
    parser.add_argument('source', type=Path)
    parser.add_argument('--rom', required=True, type=Path)
    parser.add_argument('--ram', type=Path)
    parser.add_argument('--format', choices=('hex', 'bin'), default='hex')
    args = parser.parse_args()
    try:
        images = assemble(args.source.read_text(encoding='utf-8'))
        if images['data'] and args.ram is None: raise AssemblyError('для секции .data укажите --ram')
        if args.ram is not None and args.rom.resolve() == args.ram.resolve(): raise AssemblyError('ROM и RAM должны быть разными файлами')
        if args.source.resolve() in (args.rom.resolve(), args.ram.resolve() if args.ram else None): raise AssemblyError('выходной файл совпадает с исходным')
        write_image(args.rom, images['text'], 32, args.format)
        if args.ram: write_image(args.ram, images['data'], 16, args.format)
    except (AssemblyError, OSError, UnicodeError) as exc:
        print(f'Ошибка: {exc}', file=sys.stderr); return 1
    return 0

if __name__ == '__main__':
    sys.exit(main())
