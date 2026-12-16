# 06. Сборка, запуск и структура проекта

## 1. Зависимости

| Инструмент | Назначение |
|---|---|
| `iverilog` | компиляция Verilog |
| `vvp` | запуск скомпилированных тестбенчей |
| `verilator` | lint RTL |
| GTKWave | просмотр VCD |
| `make` | запуск целей Makefile |

Для тестов ассемблера нужен Python 3. Для `make synth` нужен Yosys; для `make pong` — `iverilog-vpi`, C-компилятор и интерактивный терминал.

## 2. Основные команды

```bash
make test    # собрать и запустить все тестбенчи
make lint    # проверка обеих конфигураций SoC
make synth   # логический синтез для Xilinx 7-series
make timing  # Vivado: синтез, размещение, трассировка и поиск периода
make pong    # запуск в интерактивном терминале
make web     # веб-демонстрация на 127.0.0.1:8000
make clean   # удалить sim_build/
```

`make test` создаёт `sim_build/*.vvp`, `*.log` и `*.vcd`. Каталог `sim_build/` не хранится в git.

### Один тест

```bash
make sim_build/tb_task3.vvp
vvp sim_build/tb_task3.vvp
```

Аналогично можно запустить `tb_alu`, `tb_register_file`, `tb_memory`, `tb_soc`.

### Временные диаграммы

```bash
gtkwave sim_build/tb_task3.vcd
```

## 3. Структура репозитория

```text
rtl/          Verilog-модули
  ALU.v
  Register_File.v
  Program_Counter.v
  Instruction_ROM.v
  Data_RAM.v
  Video_Memory.v
  Memory_Top.v
  Control_Unit.v
  CPU_Core.v
  soc_top.v
tb/           тестбенчи
programs/     машинный код и данные
report/       схема архитектуры
docs/         документация
asm/          ассемблер на Python
bridge/       терминальный мост VPI
web/          локальный веб-интерфейс
synth/        сценарий синтеза
Makefile
variant.py
```

## 4. Схема и диаграммы

- [PNG-превью архитектуры](../report/rtl-schema.png) · [drawio](../report/rtl-schema.drawio)
- [Временные диаграммы](waveforms/README.md)

## 5. Синтез

```bash
make synth
```

Сценарий `synth/xc7.ys` собирает `game_soc` с прошивкой Pong для семейства Xilinx 7-series средствами Yosys; полный лог — `sim_build/synth-xc7.log`. На Yosys 0.33 получено 400 LUT, 364 FDRE, по одному RAMB18E1 и RAMB36E1. Это оценка после логического синтеза, не отчёт размещения на выбранной плате; у верхнего уровня 163 выходных буфера. Доступность выводов и ресурсов конкретного устройства необходимо проверять отдельно.

`Fmax` не определена: целевая FPGA, ограничения, размещение и временной анализ ещё не заданы. Для сдачи следует выполнить реализацию и timing analysis для конкретного устройства; частоту по этому отчёту утверждать нельзя.

Для анализа после трассировки в Vivado см. [14-vivado-timing.md](14-vivado-timing.md).
