# Sage II for MiST, SiDi, SiDi128 and Poseidon

[Versión en español](README_es.md)

The Sage II was made by Sage Computer Technology, of Reno (Nevada), in 1982. It is a small computer with a 68000 at 8 MHz without wait states and two
640 KB floppy disks, sold mainly for the UCSD p-System, and with CP/M-68K too. It has no screen and no keyboard: it was used from a serial terminal. This is
a new core, written for the boards of the MiST family, and it has the terminal inside.

| | Sage II |
|---|---|
| CPU | 68000 at 8 MHz (or 14) |
| RAM | 512 KB, 256 KB, 128 KB or 1 MB |
| Terminal | TeleVideo 950, VT52 / Heath H19 or ANSI, 80x24 with a status line |
| Floppy disks | two drives of 80 cylinders, 655,360 bytes: read, write and format |
| Serial ports | the one of the terminal and the modem; one of them, on the pins of the board |
| Printer | through the serial port of the board |
| Not here | the IEEE-488 port and the hard disk board of the Sage IV |

| | Poseidon | SiDi128 | MiST | SiDi |
|---|---|---|---|---|
| FPGA | EP4CGX150 | 10CL120 | EP3C25 | EP4CE22 |
| Video | 6-bit VGA | 8-bit VGA | 6-bit VGA | 6-bit VGA |
| Audio (the bell) | I2S | I2S | sigma-delta | sigma-delta |
| HDMI | – | yes, with sound | – | – |

## Installation

1. Copy the `.rbf` of your board (in `releases/`) to the SD card.
2. Copy `SAGE2.ROM` to the root of the SD card. **The ROM is not in this repository**, because it belongs to its owners. This command
   downloads it from the Sage simulator of [SIMH](https://github.com/open-simh/simh/tree/master/SAGE/FILES) and makes the file:

   ```
   python3 tools/mkrom.py
   ```

   It can be made from the `sage2` set of MAME too, or from another `.hex` file of SIMH:

   ```
   python3 tools/mkrom.py sage2.zip
   python3 tools/mkrom.py v2-3.hex
   ```

   Without the file the computer does not start: the screen stays black and only the OSD works.
3. Convert the disks to DSK and copy them (see below).

## Use

Put a system disk in *Drive 0* and use *Reset*. The ROM tests the memory (about four seconds) and starts from the floppy disk. Without a disk it asks for one: put
it in and press a key, or `Q` for the debugger of the ROM. With *Start* in *Debugger* it goes there directly.

The disks of [SIMH](https://github.com/open-simh/simh/tree/master/SAGE/FILES) are good to begin with: `cpm68k12.imd` is CP/M-68K 1.2 and `system.imd` the UCSD p-System IV.13.

### Disks

The core reads, writes and formats raw images of 512 byte sectors, by cylinder, side and number. IMD (ImageDisk) and TD0 (Teledisk) images have to be converted:

```
python3 tools/disk2dsk.py disk.imd
python3 tools/disk2dsk.py <folder> <output folder>
```

The format comes from the size: 655,360 bytes (80 cylinders, 2 sides, 8 sectors) is the normal one. Disks of 9 and 10 sectors, of 40 cylinders and of one side are good
too (163,840, 184,320, 204,800, 327,680, 368,640, 409,600, 737,280 and 819,200 bytes). The disk can be changed in the OSD at any moment: the command that is going on ends with an error and nothing of it goes to the new disk (`rtl/user_io_sd.v` and
`rtl/sage_fdc.sv`; `sim/sd.sh` checks it). But a program that goes on working, as a formatter, gives new commands, and those do go to the new disk: wait until it
ends.

For a blank disk, make a file of 655,360 bytes and format it.

### Terminal

*Terminal* in the OSD chooses which one it is. Each program sends the orders of its own, so they have to match:

| Option | Good for |
|---|---|
| TeleVideo 950 | 925, 920, 912, ADM-3A and SOROC. The CP/M-68K 1.2 of SIMH is set up for it |
| VT52 / H19 | DEC VT52 and Heath/Zenith H19, with its graphics and its line 25 |
| ANSI | VT100, with the insert and delete of the VT102 |

The p-System comes without a set up, as for a teletype: it works with the three, but its screen editor needs to know which one there is. The disk has the files
`TV925.MISCINFO`, `VT52.MISCINFO`, `H19.MISCINFO`, `ANSI.MISCINFO` and others.

| Key | Terminal |
|---|---|
| arrows, Home, F1 to F10 | the codes of the chosen terminal |
| Insert, Del | insert a character, DEL (7F) |
| Shift and Del, Shift and Tab | delete a character, back tab |
| End | LINE FEED |

### OSD

| Option | Notes |
|---|---|
| Drive 0, 1 | the floppy disks |
| Drive Speed | Fast does not wait for the disk to turn |
| Write Protect | protects one disk or both |
| Memory | 512 KB (the full machine), 256 KB, 128 KB or 1 MB. Not everything works with 128 KB: the p-System IV.13 and the formatter of CP/M-68K need more. A change starts it again |
| CPU | 8 MHz, without wait states, or 14 MHz |
| Start | from the floppy disk, or the debugger of the ROM. They are the switches of the back. A change starts it again |
| Drives | 96 TPI (80 cylinders) or 48 TPI (40), another switch. A change starts it again |
| Terminal | see above |
| Terminal Speed | from 19200 to 300 baud, more switches. A change starts it again |
| Serial Port | what goes to the serial pins of the board: the modem port; the terminal one, at the same time as the screen, to use also a real terminal; or the printer, at 9600 8N1 |
| Monitor | green, amber, white or cyan |
| Keyboard | US or Spanish (with the symbols of AltGr) |
| Reset | the button of the machine |

The LED lights while a disk is used. When *Serial Port* is not *Printer* the printer is always ready, and what is printed is lost.

| | MiST | SiDi | SiDi128 | Poseidon |
|---|---|---|---|---|
| TX / RX | 46 / 31 | D1 / B1 | AB18 / AB16 | AF4 / AE5 |

They are 3.3 V signals.

## Video

The core makes the terminal, so the signal is the standard one: 640x480 at 60 Hz (25.2 MHz, 800 dots in a line, 31.5 kHz). With the scandoubler disabled in the settings of
the firmware it is 15.75 kHz, 240 lines at 60.1 Hz, not interlaced, with other letters that are not so tall. The HDMI of the SiDi128 is always 640x480.

On the SiDi128 the ARM of the board sets up the HDMI transmitter 1-2 s after loading the core, so the computer waits 2.5 s at power on.

## Status

It compiles and meets the timing on the four boards (MiST with Quartus 13.1, the others with 17.0):

| | MiST | SiDi | SiDi128 | Poseidon |
|---|---|---|---|---|
| Logic elements | 14,266 (58 %) | 13,910 (62 %) | 15,124 (13 %) | 14,005 (9 %) |
| M9K memory blocks | 34 of 66 | 34 of 66 | 43 of 432 | 34 of 720 |
| Worst setup / hold | 0.57 / 0.13 ns | 0.40 / 0.14 ns | 0.53 / 0.13 ns | 1.35 / 0.07 ns |

It has been tested in simulation with the whole machine: CP/M-68K 1.2 (with MINCE, PIP and SAGE4UTL) and the UCSD p-System IV.13. **It has not been tested on a board
yet.** The wait times of the computer are approximate.

## Files

| | |
|---|---|
| `rtl/sage2.sv` | the computer: map, clocks, interrupts |
| `rtl/sage_chips.sv` | 8253, 8259, 8251 and 8255 |
| `rtl/sage_fdc.sv` | uPD765 and the drives |
| `rtl/sage_term.sv`, `sage_kbd.sv` | the terminal and its keyboard |
| `rtl/sage_video.sv`, `sage_screen.sv`, `sage_font.sv` | the picture, its memory and the letters |
| `rtl/sdram_sage.sv` | the SDRAM |
| `tools/` | ROM, disks, letters and projects of the boards |
| `sim/` | simulation with Verilator. See `PROGRESO.md` (in Spanish) |

## Credits

- **Jorge Cwik**: [fx68k](https://github.com/ijor/fx68k), the 68000.
- **Holger Veit**: the Sage simulator of [SIMH](https://github.com/open-simh/simh), a reference for the chips, and its ROMs and disks, used for the tests.
- **Curt Coder**: the `sage2` driver of MAME, a reference for the connections of the board.
- **Frederic Cambus**: [Spleen](https://github.com/fcambus/spleen), the 8x16 letters (BSD, `LICENSE.spleen`). **Daniel Hepper**: [font8x8](https://github.com/dhepper/font8x8), the 8x8 ones.
- **Manuel Teira**: the structure of the ports and the MiST modules. **Gyorgy Szombathelyi**: the modules and the HDMI of the MiST family.

## Thanks

- To the **[Retro-Wiki](https://www.retrowiki.es) FPGA-dev Team**.

## AI help and resources

Parts of this core have been developed with the help of Claude (Anthropic): code, simulation and documentation. The access was
provided by [Advanced Computer Trading, S.L.](https://www.actsl.com), which has authorised its publication. The design decisions, the
integration, the hardware tests and the final review are the author's.

## License

This program is free software: you can redistribute it and/or modify it under the terms of the GNU General Public License as
published by the Free Software Foundation, either version 3 of the License, or (at your option) any later version. See [LICENSE](LICENSE).
Third party files keep their own notices.

## Disclaimer

This project is provided "as is", without warranty of any kind. The authors are not liable for any damage that may come from its use; use
it at your own risk.

---

By Shaeon (Carlos Palmero).
