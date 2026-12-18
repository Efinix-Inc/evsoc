# AGENTS.md — cam_single (ISP example design)

Scope: everything under `cam_single/`. The repo-root `AGENTS.md` still applies (build and program with the toolkit, §3; "Never" rules, §4); this file adds what is specific to the single-camera ISP design and tells you which doc in `docs/` to read. **Precedence:** user → root `AGENTS.md` → this file → `docs/` → README/Efinix guides.

## 1. What this design is

One Raspberry Pi camera (IMX219 or IMX708, 1920×1080 RAW10) → pre-processing (gain, demosaic, crop/scale, optional grayscale) → DMA into external memory → optional RISC-V or hardware Sobel/dilation/erosion → DMA → display. Seven self-contained project folders, one per board/resolution:

| Folder | Board | Memory | Display | `FRAME_*` |
|---|---|---|---|---|
| `T120F324_1280_720`, `T120F576_1280_720` | Trion T120 | DDR3 | LVDS→HDMI | 1280×720 |
| `T120F324_640_480`, `T120F576_640_480` | Trion T120 | DDR3 | LVDS→HDMI | 640×480 |
| `Ti60F225_dsi` | Titanium Ti60 | HyperRAM | MIPI DSI | 540×540 |
| `Ti125F225_hdmi` | Titanium Ti125 | DDR3L (soft ctrl) | ADV7511 HDMI | 1920×1080 |
| `Ti180J484_hdmi` | Titanium Ti180 | hard DDR | ADV7511 HDMI | 1920×1080 |

Shared RTL files (`common_apb3.v`, `cam_picam_v2.v` except Ti60, register headers) are identical copies across folders: a fix to one usually belongs in all seven. Board-specific files (tops, `peri.xml`, `.sdc`, `.xml`, display, memory glue) differ — change only the boards asked for.

## 2. The docs and what each one is for

**Open docs on demand only.** Open at most the one doc the task needs, and only when you must change or explain that part of the design. For build, flash, port, seed/timing-sweep or other routine tasks, follow the root `AGENTS.md` and the toolkit skills and skip `docs/`.

### A. RTL design

| Doc | What it explains | Read it when you… |
|---|---|---|
| [`docs/rtl-architecture.md`](../docs/rtl-architecture.md) | Per-board feature table, full module hierarchy with file paths, bus topology (APB 0/1, AXI slave A, memory ports), clock-domain table, known RTL gaps | need to find which file implements a block or how blocks connect |
| [`docs/top-level-design.md`](../docs/top-level-design.md) | `edge_vision_soc.v`: compile-time defines (`evsoc_defines.v`, `SOFT_TAP`, `SIM`), port groups, reset equations per board, interrupts into the SoC, CDC pattern | change top-level ports, resets, PLL lock usage or interrupts |
| [`docs/camera-subsystem.md`](../docs/camera-subsystem.md) | MIPI/CSI-2 RX per board, RAW10 filtering, pre-processing pipeline, crop vs scale, 64-bit pixel packing, capture/trigger handshake, pixel clock, debug flags | touch `source/cam/`, the CSI-2 IPs, or frame capture |
| [`docs/dma-controller.md`](../docs/dma-controller.md) | DMA IP channel map (0–5, stream widths, clocks), memory-side port per board, APB control/interrupt wiring, RTL↔firmware transfer-length table | change DMA wiring, add a stream, or debug a hung channel |
| [`docs/display-subsystem.md`](../docs/display-subsystem.md) | LVDS / DSI / HDMI-YUV implementations, timing sources, how the display reads frames, resolution-change places | change display timing/resolution or the output path |
| [`docs/image-processing.md`](../docs/image-processing.md) | Where processing happens (camera, RISC-V, accelerator), accelerator data path, modes, AXI register map, how to plug in your own accelerator | modify Sobel/dilation/erosion or add an accelerator |

### B. Embedded software

| Doc | What it explains | Read it when you… |
|---|---|---|
| [`docs/software-overview.md`](../docs/software-overview.md) | Folder layout (generated vs hand-written), software layers, base-address macros, build/run/check in brief | need the app/folder layout or which macro holds a base address |
| [`docs/firmware-architecture.md`](../docs/firmware-architecture.md) | Every `evsoc_*` app and its purpose, mandatory `main.c` section layout, execution flow, trap/interrupt path, board `#if` selection | add/modify an app or `main.c` |
| [`docs/hal-and-drivers.md`](../docs/hal-and-drivers.md) | Register HAL headers, camera/HDMI/DMA/utility drivers, generated Sapphire drivers, reuse rules | need a helper or a register access |
| [`docs/camera-configuration.md`](../docs/camera-configuration.md) | Camera bring-up per board, I2C auto-detection table, sensor size/lanes/format, runtime APB controls, troubleshooting | change camera init, add a sensor, debug "no camera" |
| [`docs/dma-configuration.md`](../docs/dma-configuration.md) | `dma_init()`, channel macros, buffer addresses per board, transfer calls and lengths, polling vs interrupt, cache invalidation | start/monitor DMA or move buffers |
| [`docs/application-flow.md`](../docs/application-flow.md) | Boot sequence and UART evidence, demo modes `a`–`g` and DIP modes, per-frame sequence, expected board result, profiling | change processing modes or verify on hardware |

### C. Project, SoC and HW/SW integration

| Doc | What it explains | Read it when you… |
|---|---|---|
| [`docs/project-configuration.md`](../docs/project-configuration.md) | `edge_vision_soc.xml` sections; **seed, placer effort, optimization level per project**; `peri.xml` PLLs/blocks; SDC rules | tune P&R, edit pins/clocks, add files to the project |
| [`docs/sapphire-soc-bsp.md`](../docs/sapphire-soc-bsp.md) | `settings.json` → generated `soc.h`/`bsp.h`; **cores, ISA extensions, caches, frequencies, PLIC interrupt IDs, address map** per board | need an interrupt ID/address, or change the SoC |
| [`docs/hw-sw-integration.md`](../docs/hw-sw-integration.md) | Every RTL↔firmware contract: APB register table, AXI regs, DMA lengths/arm order, resolution, memory, build flags; change checklist | change anything that crosses the HW/SW boundary |

## 3. cam_single-specific rules

- `SINGLE_CAM` in `evsoc_defines.v`; never define `DUAL_CAM` here (that is `cam_dual/`). `hw_accel_*_dual_cam.v` and `common_apb3_dualCam.v` exist in every folder but are not instantiated — leave them alone.
- Single-cam firmware uses DMA channels 0, 2, 3, 4 only; channels 1 and 5 exist only on T120 RTL.
- The accelerator expects grayscale input (`rgb_gray = 1` or the software grayscale buffer).
- Ti60 is fixed at 540×540 (crop + 2× downscale, 2× upscale in the display); don't apply the T120/Ti180 resolution procedure to it.
- Ti125: see root `AGENTS.md` §1 (Efinity 2026.2+, `docs/Ti125F225_hardware_setup.md`, flash through JTAG Bridge with `flash.cmd`; never another board's erase size or `--mode active`).
- Firmware reads per-board buffers from `board_config.h` (Ti60 HyperRAM addresses differ); copy from the same app in the same project.

## 4. Keeping these docs right

- When you change RTL, registers, DMA formulas, settings or project options documented here, update the matching doc in the same change.
- Discrepancies already found are noted in the docs (a "Known discrepancies" section in some, inline notes in others) — report them, don't fix unless asked.
- If a doc and the code disagree, the code wins; say so and cite both.
