# Application flow and processing modes

> Covers both designs: the single-camera ISP design (`cam_single/`, all boards) first, then [Dual camera](#dual-camera-cam_dual) (`cam_dual/`, T120 only), which lists only what differs.

## Common start-up (all apps)

1. UART: `Hello Efinix Edge Vision SoC!!`
2. Camera (+ T120 HDMI bridge) init — UART `Init Camera.....`, `Camera0 detected: …`, `Done !!`
3. `Init DMA..... Done !!`
4. Colour bar (green / blue / red / blue quarters, red 3×3 dots in the corners) written to `CAM_START_ADDR`, display DMA started, shown for 5 s. Seeing it proves display + DMA + RISC-V work (README FAQ 3).
5. Main loop.

## `evsoc_ispExample` loop

RGB capture into `CAM_START_ADDR`; display keeps self-restarting from the same buffer → live video.

## `evsoc_ispExample_demo` modes (UART key)

| Key | `select_demo_mode` | Camera output | RISC-V | Accelerator (`hw_accel_mode`) | Display buffer |
|---|---|---|---|---|---|
| `a` | 0 | RGB | — | — | `CAM_START_ADDR` |
| `b` | 1 | RGB | `rgb2grayscale` | — | `GRAYSCALE_START_ADDR` |
| `c` | 2 | RGB | `rgb2grayscale` | Sobel (0) | `SOBEL_START_ADDR` |
| `d` | 3 | grayscale (HW) | — | — | `CAM_START_ADDR` |
| `e` | 4 | grayscale (HW) | — | Sobel (0) | `SOBEL_START_ADDR` |
| `f` | 5 | grayscale (HW) | — | Sobel + dilation (1) | `SOBEL_START_ADDR` |
| `g` | 6 | grayscale (HW) | — | Sobel + erosion (2) | `SOBEL_START_ADDR` |

The UART RX interrupt (`SYSTEM_PLIC_SYSTEM_UART_0_IO_INTERRUPT`) changes the mode; the display DMA runs without self-restart and is re-triggered per frame with the buffer for the current mode.

Known discrepancy (report, don't fix): in mode `c` the camera outputs RGB (grayscale is enabled only for modes > 2) and the active `dmasg_input_memory` line feeds the accelerator from `CAM_START_ADDR`; the `GRAYSCALE_START_ADDR` line is commented out. So the accelerator processes the R byte of the RGB frame, not the software grayscale result the menu/README describe.

## `evsoc_ispExample_demo2` modes (DIP switches, read at boot)

| `{dip1,dip0}` | Mode |
|---|---|
| `00` | Capture + display |
| `01` | SW grayscale + HW Sobel |
| `10` | HW grayscale + HW Sobel |
| `11` | HW grayscale + HW Sobel + dilation |

Read once from APB reg 13; reset the board after changing switches.

## Per-frame sequence (any mode)

```
APB rgb_gray ─▶ start S2MM ch0 ─▶ pulse cam_dma_init_done ─▶ pulse trigger ─▶ wait ch0 ─▶ invalidate cache
 └▶ [SW grayscale]
 └▶ [accel: thresh, mode ─▶ start MM2S ch4 (flush-length) ─▶ start S2MM ch3 ─▶ pulse accel init ─▶ wait both ─▶ invalidate]
 └▶ [demo: re-trigger display on selected buffer]
```

## Expected board result (cannot be checked by an agent)

- UART lines above are the evidence an agent can capture (`efinix-uart`).
- Display (report as unverified): colour bar 5 s → live video; edge modes show white edges on black. All-black with sparse dots in Sobel modes → lower the threshold (`write_u32(100, EXAMPLE_AXI4_SLV + REG0)`) or point the camera at high-contrast objects (README FAQ 5).

## Performance

Use `evsoc_ispExample_timestamp` (prints processing cycles over `PROFILING_LOOP` frames and timer Hz) and APB reg 12 (camera FPS). Never quote FPS or timing you did not measure.

---

## Dual camera (`cam_dual`)

### Start-up

1. UART `Hello Efinix Edge Vision SoC (Dual-Camera)!!`
2. `Init Camera.....`, HDMI init, `Camera0 detected: …`, `Camera1 detected: …`
3. `Init DMA..... Done`
4. Colour-bar test pattern, display DMA started on `HW_ACCEL_START_ADDR`
5. Main loop (capture both → merge → display shows merged buffer)

### `evsoc_dualCam_demo` modes (UART key)

| Key | `select_demo_mode` | Cam output (both) | `hw_accel_mode2` | `hw_accel_mode` | ch4 source / ch5 source | Result |
|---|---|---|---|---|---|---|
| `a` | 0 | RGB | 0 left/right | 0 | cam1 / cam2 | Left half cam 1, right half cam 2 |
| `b` | 1 | RGB | 1 overlay | 0 | cam1 / cam2 | Cam 1 full + cam 2 overlay |
| `c` | 2 | RGB | 1 overlay | 0 | cam2 / cam1 | Cam 2 full + cam 1 overlay |
| `d` | 3 | grayscale | 1 overlay | 1 | cam1 / cam2 | Cam 1 grayscale + cam 2 Sobel overlay |
| `e` | 4 | grayscale | 1 overlay | 3 | cam1 / cam2 | Sobel on both |

`hw_accel_mode = 2` (source 1 Sobel, source 2 passthrough) exists in RTL but no demo key selects it.

### `evsoc_dualCam`

Fixed: RGB, `hw_accel_mode = 0`, `hw_accel_mode2 = 0` (left/right). Change via the commented toggles in `main.c`. After the loop body it prints the accelerator and APB debug registers — use them as UART evidence.

### Expected board result

- Agent-verifiable: UART banner, both `Camera… detected` lines, debug register dumps (e.g. read-check values `0xABCD1234` at accel reg 4 and `0xABCD5678` at APB reg 9), selfCheck PASS/FAIL.
- Display (report as unverified): colour bar, then merged view; overlay is in the top-right corner, 50 px from the top and right edges, 1/4 size.

### Performance

No timestamp app exists for dual camera; per-camera FPS is in APB regs 13 and 17. Do not quote throughput you did not measure.
