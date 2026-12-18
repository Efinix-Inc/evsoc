# Firmware architecture

> Covers both designs: the single-camera ISP design (`cam_single/`, all boards) first, then [Dual camera](#dual-camera-cam_dual) (`cam_dual/`, T120 only), which lists only what differs.

## Apps (`software/standalone/`)

| App | Purpose | Mode selection | Notes |
|---|---|---|---|
| `evsoc_ispExample` | Minimal: camera → memory → display | none (edit `main.c`) | Reference for the capture loop |
| `evsoc_ispExample_demo` | All 7 demo modes `a`–`g` | UART key, handled in the UART interrupt | Source of the DMA length formulas |
| `evsoc_ispExample_demo2` | 4 modes `00`–`11` | DIP switches, read once at boot from APB reg 13 (`select_demo_mode`) | Reset board to change mode |
| `evsoc_ispExample_sim` | Variant of the capture flow for the `sim/` testbench | none | Its image is `sim/evsoc_ispExample_sim.bin` (`run.py -b` to override) |
| `evsoc_ispExample_timestamp` | Profiles `PROFILING_LOOP` (100) frames with `clint_getTime` | edit `main.c` | Prints cycles, timer Hz, FPS formula |
| `evsoc_selfCheck` | Register/DMA/pipeline regression | none | `selfCheck/test_hw_init.c`, `test_dma.c`, `test_pipeline.c`, `test_harness.h`, `test_golden.h`; prints a PASS/FAIL report |
| `evsoc_writeFlash` / `evsoc_readFlash` | Store/read a frame in SPI flash | — | T120 640×480 only; uses the `default.ld` exception in UG-EVSOC |

## `main.c` section layout (keep it)

Every `main.c` is organised with banner comments; keep the order and the commented-out toggles:

1. Includes and buffer macros (`cam_array`, `grayscale_array`, `sobel_array` cast from `board_config.h` addresses).
2. `UART & DMA-RELATED FUNCTIONS` — `*_active` flags, `externalInterrupt()` (PLIC claim loop), demo: `uart_demo_mode_selection()`, `trigger_next_display_dma()`.
3. `DEMO-RELATED FUNCTIONS` (demo apps) — menu print.
4. `main()`:
   - `SETUP PICAM & HDMI DISPLAY` — board `#if` blocks.
   - `SETUP DMA` — `dma_init()`, `dmasg_priority()`.
   - `Trigger Display` — colour-bar test pattern, start display DMA, `msDelay(5000)`.
   - `while(1)`: `CAMERA CAPTURE` → `RISC-V Processing` → `HW Accelerator`.

## Execution flow

```
reset ─▶ crt0 (BSP start.S, entry 0x1000 for JTAG) ─▶ main()
  bsp_printf("Hello Efinix Edge Vision SoC!!")
  camera reset via APB, HDMI bridge init (T120), cam0_init() over I2C
  dma_init(): PLIC threshold/enable/priority for userInterruptA, mtvec = trap_entry, MIE
  colour bar written to CAM_START_ADDR, display DMA started (self-restart)
  loop:
    camera S2MM start → APB cam_dma_init_done pulse → APB trigger pulse → wait dmasg_busy → data_cache_invalidate_all()
    [optional] SW rgb2grayscale (isp.h)
    [optional] accel regs → MM2S ch4 + S2MM ch3 → accel dma_init_done pulse → wait → invalidate
```

## Interrupts and traps

- `dma.c`: `dma_init()` enables `PLIC_DMASG_CHANNEL` (= `SYSTEM_PLIC_USER_INTERRUPT_A_INTERRUPT`) and machine external interrupts; `trap()` dispatches `CAUSE_MACHINE_EXTERNAL` to `externalInterrupt()`; anything else calls `crash()` (prints `*** CRASH ***` and hangs).
- `externalInterrupt()` in `main.c` loops `plic_claim` / `plic_release`. Demo also handles `SYSTEM_PLIC_SYSTEM_UART_0_IO_INTERRUPT`.
- The default capture loop **polls** `dmasg_busy()`; interrupt-driven display re-triggering is shown in README FAQ 9.

## Board selection

`board_config.h` defines exactly one `BOARD_*` (`BOARD_T120F324`, `BOARD_T120F576`, `BOARD_Ti60F225`, `BOARD_Ti125F225`, `BOARD_Ti180J484`) plus feature flags (`HAS_HDMI`, `HAS_MIPI_RST`, `HAS_DSI`). `main.c` uses `#if defined(BOARD_…)` blocks for camera reset and HDMI init.

Known bug: `defined(BOARD_T120576)` (missing `F`) in `evsoc_ispExample`, `_demo`, `_demo2`, `_timestamp` skips HDMI init on T120F576. Fix only when asked, in all copies.

## Known discrepancies (report, don't fix)

- `evsoc_selfCheck/src/main.c` in `cam_single` prints `=== Dual-Camera SoC Regression Suite ===`.
- `board_config.h` header says "Auto-generated … Do not edit manually"; it is maintained by hand.

---

## Dual camera (`cam_dual`)

### Apps

| App | Purpose | Mode selection |
|---|---|---|
| `evsoc_dualCam` | Reference loop: capture both cameras, merge, display; then dumps AXI and APB status registers | Edit the commented `write_u32` / `EXAMPLE_APB3_REGW` toggles in `main.c` |
| `evsoc_dualCam_demo` | Demo modes `a`–`e` | UART RX interrupt (`SYSTEM_PLIC_SYSTEM_UART_0_IO_INTERRUPT`, priority 2) |
| `evsoc_selfCheck` | `selfCheck/test_hw_init.c`, `test_dma.c`, `test_pipeline.c` (+ `test_harness.h`, `test_golden.h`); prints `=== Dual-Camera SoC Regression Suite ===` and a PASS/FAIL report | none |

No `_sim`, `_timestamp`, `_demo2`, or flash apps in cam_dual.

### `main.c` layout (keep it)

1. Includes, `*_active` flags for all six DMA channels.
2. `UART & DMA-RELATED FUNCTIONS` — `externalInterrupt()` claim loop checking each active channel with `dmasg_busy()`; demo adds UART mode selection.
3. `main()`:
   - `SETUP PICAM & HDMI DISPLAY`: `Set_MipiRst(1/0)` → `hdmi_i2c_init` + `hdmi_init` → `cam0_init(I2C_CTRL_CAM0)` → `cam1_init(I2C_CTRL_CAM1)`
   - `SETUP DMA`: `dma_init()`, `dmasg_priority()`
   - `Trigger Display`: test pattern, display DMA from `HW_ACCEL_START_ADDR`
   - `while(1)`: `CAMERA CAPTURE` (both) → `HW Accelerator` (merge)
   - `evsoc_dualCam` only: `Check AXI4 Slave Status (HW Accelerator)` and `Check APB3 Slave Status (Camera & Display)` blocks that print every debug register.

### Execution flow

```
main → banner → camera/HDMI init → dma_init (PLIC + trap) → colour bar + display DMA
loop:
  cam1/cam2 rgb_gray → start ch0, ch1 → pulse init_done (reg 4, reg 8) → pulse trigger (reg 2, reg 6)
  wait ch0 && ch1 → invalidate D-cache
  accel: thresh, mode, mode2 → start ch4 (source 1), ch5 (source 2), ch3 (output) → pulse accel reg 3 → wait → invalidate
```

Traps: `dma.c` (`dma_init`, `trap`, `crash`) is the same as single-cam.

### Board selection

Only `BOARD_T120F324` / `BOARD_T120F576` (`#if defined(BOARD_T120F324) || defined(BOARD_T120F576)` around HDMI includes). The `BOARD_T120576` typo from `cam_single` is not present here.
