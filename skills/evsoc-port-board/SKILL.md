---
name: evsoc-port-board
description: "Run the EVSoC design on a customer's own board or another Efinix device by copying the closest project folder and changing device, pins, clocks, memory, display and board settings. Use when moving EVSoC to custom hardware or a device that has no project folder yet."
---

# evsoc-port-board

Move EVSoC to a board or device that has no project folder. The design is not parameterised across boards:
each project folder is a self-contained copy, so a port starts from the closest one.
Background: `docs/rtl-architecture.md` (per-board feature table), `docs/project-configuration.md`.

## 1. Find the board facts yourself, then confirm them once
Ask the user only which board it is: an Efinix development kit (name and FPGA), or their own board (ask for
its schematic PDF or pin list as a file). Then find the facts below yourself, in this order:

1. **An Efinix design that already runs on that board.** Its `.peri.xml` (pins, PLLs, MIPI/DDR blocks) and
   `.sdc` are tested assignments; copy them rather than re-reading the schematic.
   - EVSoC project folders (table in §2).
   - [TinyML](https://github.com/Efinix-Inc/tinyml) `tinyml_vision/` and `tinyml_hello_world/`: EVSoC-based
     camera and HDMI designs for Ti60F225, Ti180J484 and **Ti375C529** (`Ti375C529_multicore_demo`, the only
     camera + HDMI + DDR design for that kit).
2. **The toolkit's pin map**, for a kit that has one in `agent-toolkit/boards/` (Ti125F225, Ti180J484, Ti375C529,
   Ti375N1156, T120F324, T120F576; plug-in cards in `boards/cards/`): skill efinix-board-pins. It gives the ball, bank,
   net and connected part, so the schematic is only needed for what the map doesn't show. Check the board revision.
3. **The development kit schematic**, for a kit without a pin map (Ti60F225, Ti180M484) or a missing detail:
   `https://www.efinixinc.com/support/docsdl.php?s=ef&pn=<code>`. Codes that resolve: `TI60F225-BRD-SCHM`,
   `TI125F225-BRD-SCHM`, `TI180J484-BRD-SCHM`, `TI180M484-BRD-SCHM`, `TI375C529-BRD-SCHM`,
   `TI375N1156-BRD-SCHM`, `T120F324-BRD-SCHM`. A valid code redirects to a PDF (`/docs/<name>.pdf`); one that
   lands on the HTML page `/support/docs.php` does not exist: ask the user for the file. Save it in
   `.agent-cache/` and read it directly, or as text with
   `pdftotext -layout` (Git Bash, Linux). Net names sit next to the FPGA balls, and the clock sheet lists each
   oscillator with its frequency and bank.
4. **The kit user guide**, for jumpers, connectors and default settings: search efinix-docs first; without it, open
   the guide PDF (links in `README.md`).
5. **The user's own board:** the same reading of the schematic or pin list they gave you.

Facts to fill in:

| Fact | Where it usually is |
|---|---|
| FPGA device, package, speed grade | Design `.xml` `<efx:device_info>`; schematic title block |
| Camera: MIPI RX block and lanes, I2C pins, reset/enable pin | Design `.peri.xml` (`o_cam_rstn`, I2C GPIOs); pin map or schematic camera-connector sheet |
| Memory: type, size, wiring | Design memory IP and `.peri.xml`; pin map parts file or schematic memory sheet (part number gives the size) |
| Display: HDMI transmitter, LVDS bridge or DSI panel, and its pins | Design display pins (`hdmi_yuv_*`, LVDS, DSI); pin map or schematic |
| Oscillators: frequency and pin | Design PLL reference clocks; pin map and its parts file, or schematic clock sheet |
| UART, flash part, configuration mode | Design UART pins; pin map, or schematic USB/FTDI and configuration sheets |

Write the table to `.agent-cache/port-<board>.md` with the source of every row (file, or schematic sheet and
net name). Where a design and the pin map or schematic both give a pin, they must agree; report any mismatch. Show the
table to the user once and wait for their yes before changing files. Ask only for what no source gives
(for example, which connector to use when the board has several); leave anything else unknown rather than
guessing it. The JTAG cable needs no question: skill efinix-board finds it.

## 2. Pick the starting folder
| New board has | Start from |
|---|---|
| Trion device, DDR3, LVDS output | `cam_single/T120F324_*` or `T120F576_*` |
| Titanium, HyperRAM, MIPI DSI panel | `cam_single/Ti60F225_dsi` |
| Titanium, DDR3L with soft controller, HDMI | `cam_single/Ti125F225_hdmi` |
| Titanium with hard DDR, HDMI | `cam_single/Ti180J484_hdmi` |
| Ti375C529 development kit | `cam_single/Ti180J484_hdmi`; take pins, clocks and the MIPI and DDR blocks (they differ from Ti180's) from TinyML `Ti375C529_multicore_demo` |

Copy the whole folder under a new name next to the others; don't share files between folders.

## 3. Change it, in this order
1. **Device:** `<efx:device_info>` in `edge_vision_soc.xml` (skill efinity-project-new or efinity-interface).
   Board-level checks (configuration mode, flash, I/O banks, voltages): skill migrate-board.
2. **Pins and clocks:** `edge_vision_soc.peri.xml` through skill efinity-interface. Keep instance and pin names
   equal to the top-level ports. Take PLL settings from the user's oscillators; never invent frequencies.
   Re-check every clock consumer and `MIPI_PCLK_CLK_RATE` after a PLL change.
3. **Memory:** keep the memory type of the starting folder if you can. A different memory means a different
   controller IP, top-level glue and buffer addresses: agree that scope with the user first, then follow skill
   efinity-external-memory.
4. **SoC:** `ip/SapphireSoc/settings.json` (frequencies, external memory size), then regenerate with
   `agent-toolkit\tools\gen_soc.cmd <project>`; see `docs/sapphire-soc-bsp.md`.
5. **Firmware:** in every app's `board_config.h`, the board selection, `FRAME_*` and buffer addresses (skill
   evsoc-dma); I2C controllers for the camera and, on T120, the HDMI bridge.
6. **Resolution or display changes:** skill evsoc-resolution.

## 4. Check
- Build with timing (root `AGENTS.md` §3); close timing with skills efinity-timing and efinity-seed-sweep.
- Flash: `flash.cmd` picks SPI Active or JTAG Bridge from the device. A device or flash it has no entry for
  needs the user's programming settings.
- Bring-up: skill evsoc-bringup. Report the port as unverified until the UART shows the boot message and the
  camera line.
