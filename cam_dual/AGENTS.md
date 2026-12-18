# AGENTS.md — cam_dual (dual-camera example design)

Scope: everything under `cam_dual/`. The repo-root `AGENTS.md` still applies (build and program with the toolkit, §3; "Never" rules, §4); this file adds what is specific to the dual-camera design and tells you which doc in `docs/` to read. Each doc covers the single-camera design first; the dual-camera design is in its **Dual camera (`cam_dual`)** section, which lists only what differs, so read that section and the shared parts it points back to. **Precedence:** user → root `AGENTS.md` → this file → `docs/` → README/Efinix guides.

## 1. What this design is

Two Raspberry Pi cameras (IMX219 and/or IMX708, each 1920×1080 RAW10) are captured into DDR by DMA channels 0 and 1; a dual-input accelerator reads both (channels 4 and 5), merges them (left/right halves, or main frame + 1/4-size overlay) with optional Sobel per source, writes the result (channel 3), and the display shows it (channel 2). Trion T120 only:

| Folder | Board | Output |
|---|---|---|
| `T120F324_1280_720_dualCam` | T120 BGA324 | 1280×720 LVDS→HDMI |
| `T120F576_1280_720_dualCam` | T120 BGA576 | 1280×720 LVDS→HDMI |

The two folders share RTL and firmware sources; they differ in `peri.xml`, SDC, project `.xml` (seed), `settings.json` (`DEVKIT`) and `BOARD_*`. The top `edge_vision_soc.v` and `source/` are identical to `cam_single/T120F324_1280_720` except for `DUAL_CAM`; the **Dual camera** section of each doc points back to the single-camera part above it for blocks that are unchanged.

## 2. The docs and what each one is for

**Open docs on demand only.** Open at most the one doc the task needs, and only when you must change or explain that part of the design. For build, flash, port, seed/timing-sweep or other routine tasks, follow the root `AGENTS.md` and the toolkit skills and skip `docs/`.

### A. RTL design

| Doc | What it explains | Read it when you… |
|---|---|---|
| [`docs/rtl-architecture.md`](../docs/rtl-architecture.md) | Folder differences, module hierarchy with the dual-only blocks, two-camera → merger → display data path, buses/clocks | need to find which file implements a block or how the two camera paths connect |
| [`docs/top-level-design.md`](../docs/top-level-design.md) | What `DUAL_CAM` switches in `edge_vision_soc.v`, MIPI RX 2 / I2C 2 / `cam2_rstn` ports, shared reset, interrupts | change top-level ports, defines or resets |
| [`docs/camera-subsystem.md`](../docs/camera-subsystem.md) | The two `cam_picam_v2` instances side by side (RX, I2C, DMA channel, buffer, registers), per-camera controls, free-running frames, debug bit layout | touch camera capture or debug one camera |
| [`docs/dma-controller.md`](../docs/dma-controller.md) | All six DMA channels (width, clock, connection), transfer-length table, bandwidth note | change DMA wiring or debug a hung channel |
| [`docs/display-subsystem.md`](../docs/display-subsystem.md) | Display path (same LVDS block), which buffer is shown, how to view one camera, resolution-change touch points incl. overlay | change display or view raw camera frames |
| [`docs/image-processing.md`](../docs/image-processing.md) | Merger data path, `hw_accel_mode` (processing) and `hw_accel_mode2` (merging) tables, overlay geometry, AXI register map, extension rules | modify the merger/Sobel or add an accelerator |

### B. Embedded software

| Doc | What it explains | Read it when you… |
|---|---|---|
| [`docs/software-overview.md`](../docs/software-overview.md) | App folders, dual-specific macros (`DUAL_CAM`, `I2C_CTRL_CAM1`, three buffers), UART evidence | need the app/folder layout or which macro holds a base address |
| [`docs/firmware-architecture.md`](../docs/firmware-architecture.md) | `evsoc_dualCam`, `_demo`, `evsoc_selfCheck`; `main.c` section layout; execution flow; status dump blocks | add/modify an app |
| [`docs/hal-and-drivers.md`](../docs/hal-and-drivers.md) | How each HAL header/driver behaves under `DUAL_CAM` | need a helper or register access |
| [`docs/camera-configuration.md`](../docs/camera-configuration.md) | Two-camera bring-up order, per-camera runtime registers, troubleshooting one missing camera | change camera init or debug detection |
| [`docs/dma-configuration.md`](../docs/dma-configuration.md) | Channel/buffer table, full per-frame DMA sequence for capture + merge, length rules | start/monitor DMA or move buffers |
| [`docs/application-flow.md`](../docs/application-flow.md) | Boot messages, demo modes `a`–`e` mapped to register values and DMA sources, expected board result | change modes or verify on hardware |

### C. Project, SoC and HW/SW integration

| Doc | What it explains | Read it when you… |
|---|---|---|
| [`docs/project-configuration.md`](../docs/project-configuration.md) | **Seed, placer effort, optimization level** per dual project, timing-closure order, design files, `peri.xml` PLLs and two MIPI RX blocks, SDC clocks | tune P&R or edit pins/clocks |
| [`docs/sapphire-soc-bsp.md`](../docs/sapphire-soc-bsp.md) | `settings.json` values (**1 core, rv32im, caches, 3 I2C**) and **PLIC interrupt IDs** for the dual SoC | need an interrupt ID or change the SoC |
| [`docs/hw-sw-integration.md`](../docs/hw-sw-integration.md) | `DUAL_CAM` consistency, full APB (regs 0–20) and AXI maps, DMA contract, resolution/memory contract, change checklist | change anything crossing the HW/SW boundary |

## 3. cam_dual-specific rules

- `DUAL_CAM` in both `evsoc_defines.v` and every app's `board_config.h`, or neither; edit only modules the design instantiates (`common_apb3_dualCam.v`, `hw_accel_wrapper_dual_cam.v`, `hw_accel_dual_cam.v`), not their single-camera counterparts.
- Register layouts differ from `cam_single` — never copy raw offsets across; use the header macros.
- All six DMA channels are in use; both accelerator inputs always need the Sobel flush length `(W*H + W + 1)*4`.
- A fix in a block shared with `cam_single/T120*` (camera, display, DMA wiring, top) may apply there too — list it, and change other folders only if asked.
- Timing is tighter than single-camera; use the toolkit skills efinity-seed-sweep and efinity-opt-sweep rather than guessing seeds; the current seed per project is in `docs/project-configuration.md`.

## 4. Keeping these docs right

Update the matching doc in the same change when you alter anything it documents. Known discrepancies are listed in the docs — report, don't fix unless asked. If doc and code disagree, the code wins; cite both.
