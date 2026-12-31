---
name: evsoc-bringup
description: "Check an EVSoC board step by step after programming: boot message, camera detection, DMA, colour bar and live video, and narrow down which block fails. Use when the board shows no UART output, no camera, a black or frozen display, or edge modes show nothing."
---

# evsoc-bringup

Work out which part of EVSoC fails on the board, using what the UART prints. An agent can read the UART
(115200 baud, skill efinix-uart) but cannot see the display: ask the user what it shows, and report display
results as the user's observation. Background: `docs/application-flow.md`.

## Expected UART output, in order
1. `Hello Efinix Edge Vision SoC!!`
2. `Init Camera.....`, then `Camera0 detected: <name> (addr: 0x..)`, then `Done !!` (Ti60: `Done`)
3. `Init DMA.....Done !!`
4. Display: colour bar for 5 s (green / blue / red / blue quarters, red dots in the corners), then live video.

## Find the first step that fails
| What you see | Likely area | Next |
|---|---|---|
| No UART output at all | Bitstream not running, wrong flash image, firmware not loaded | Skill efinix-boot-debug; `agent-toolkit\tools\flash.cmd ... --reboot` to restart from flash |
| Garbage on the UART | Wrong baud rate or SoC clock | Check 115200 and the SoC frequency in `settings.json` |
| Stops after `Hello` / at `Init Camera` | Camera I2C hangs | Skill evsoc-camera (troubleshooting) |
| `cam0 detected: None` | Cable orientation, power, unsupported sensor | Skill evsoc-camera |
| Boot completes, no colour bar | Display path: HDMI bridge init (T120 firmware), ADV7511 config (Ti125/Ti180 RTL), DSI panel (Ti60), monitor | `docs/display-subsystem.md`; ask the user about cable and monitor |
| Colour bar, then black or frozen | Camera stream or DMA | Skill evsoc-dma ("A channel hangs"); APB reg 12 (FPS) non-zero? |
| Live video, edge modes all black | Threshold too high or scene has low contrast | Lower the Sobel threshold (accelerator reg 0, default 100) or point the camera at high-contrast objects (README FAQ 5) |
| Firmware crash or trap | Firmware | Skill sapphire-riscv-debug |

## Useful checks
- `evsoc_selfCheck` is the hardware test app: build and flash it when a design app fails, to tell a hardware
  problem from a firmware one.
- APB slave 0 debug registers (`docs/hw-sw-integration.md` §1): reg 5 reads `0xABCD5678` (read path works),
  reg 6 FIFO flags, reg 11 camera DMA status, reg 12 FPS. The accelerator's reg 0x0C reads `0xABCD1234`.
- `evsoc_ispExample_timestamp` measures processing cycles; never quote FPS or timing you didn't measure.
- To read signals inside the FPGA: skill efinix-debug-core.
