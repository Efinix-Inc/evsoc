---
name: evsoc-port-board
description: "Run the EVSoC design on a customer's own board or another Efinix device by copying the closest project folder and changing device, pins, clocks, memory, display and board settings. Use when moving EVSoC to custom hardware or a device that has no project folder yet."
---

# evsoc-port-board

Move EVSoC to a board or device that has no project folder. The design is not parameterised across boards:
each project folder is a self-contained copy, so a port starts from the closest one.
Background: `docs/rtl-architecture.md` (per-board feature table), `docs/project-configuration.md`.

## 1. Collect from the user (don't guess any of it)
- FPGA device and package, and the board schematic or pin list.
- Camera connector: MIPI lanes and pins, camera I2C pins, camera reset/enable pin.
- Memory type and size (DDR3/DDR3L, LPDDR4, HyperRAM) and how it is wired.
- Display output (HDMI transmitter, LVDS bridge, MIPI DSI panel) and its pins.
- Oscillators (frequencies and pins), UART pins, flash part and configuration mode, JTAG cable.

## 2. Pick the starting folder
| New board has | Start from |
|---|---|
| Trion device, DDR3, LVDS output | `cam_single/T120F324_*` or `T120F576_*` |
| Titanium, HyperRAM, MIPI DSI panel | `cam_single/Ti60F225_dsi` |
| Titanium, DDR3L with soft controller, HDMI | `cam_single/Ti125F225_hdmi` |
| Titanium with hard DDR, HDMI | `cam_single/Ti180J484_hdmi` |

Copy the whole folder under a new name next to the others; don't share files between folders.

## 3. Change it, in this order
1. **Device:** `<efx:device_info>` in `edge_vision_soc.xml` (skill efinity-project-new or efinity-interface).
   Board-level checks (configuration mode, flash, I/O banks, voltages): skill migrate-board.
2. **Pins and clocks:** `edge_vision_soc.peri.xml` through skill efinity-interface. Keep instance and pin names
   equal to the top-level ports. Take PLL settings from the user's oscillators; never invent frequencies.
   Re-check every clock consumer and `MIPI_PCLK_CLK_RATE` after a PLL change.
3. **Memory:** keep the memory type of the starting folder if you can. A different memory means a different
   controller IP, top-level glue and buffer addresses: agree that scope with the user first.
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
