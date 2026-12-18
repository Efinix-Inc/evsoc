# Image processing — ISP pipeline and hardware accelerator

> Covers both designs: the single-camera ISP design (`cam_single/`, all boards) first, then [Dual camera](#dual-camera-cam_dual) (`cam_dual/`, T120 only), which lists only what differs.

Processing happens in three places:

| Where | What | Control |
|---|---|---|
| Camera pre-processor (`cam_picam_v2`, streaming, before memory) | RGB gain, Bayer→RGB, crop/scale, optional RGB→grayscale | APB slave 0 (`camera-subsystem.md`) |
| RISC-V firmware (`isp.h`) | Software `rgb2grayscale`, software Sobel/dilation/erosion | C code, operates on memory buffers |
| Hardware accelerator (`hw_accel_wrapper`, memory → memory via DMA ch 4 → ch 3) | Sobel edge detection, + binary dilation or erosion | AXI4 slave A registers |

## Accelerator files

| File | Role |
|---|---|
| `source/hw_accel/hw_accel_axi4.v` | AXI4 slave → simple `usr_we/waddr/wdata`, `usr_re/raddr/rdata/rvalid` register port; `axi_interrupt` (→ `axiAInterrupt`) is tied to 0 |
| `source/hw_accel/hw_accel_wrapper.v` | Register decode, CDC of settings, DMA in/out FIFOs, per-frame reset |
| `source/hw_accel/hw_accel.v` | Mode mux |
| `hw_accel_sobel_edge_detection.v`, `hw_accel_binary_dilation.v`, `hw_accel_binary_erosion.v`, `hw_accel_line_buffer.v` | 3×3 window operators |
| `ip/hw_accel_dma_in_fifo`, `ip/hw_accel_dma_out_fifo` | Stream FIFOs |
| `hw_accel_dual_cam.v`, `hw_accel_wrapper_dual_cam.v` | Present in every folder but only instantiated when `DUAL_CAM` is defined — do not edit them for single-camera work |

## Data path

```
DMA ch4 (MM2S, 32-bit) ─▶ dma_in_fifo (accepts only when rkeep is all-ones)
  ─▶ hw_accel: takes dma_rdata[7:0] (the R byte = Y of a grayscale pixel, INT_DATA_WIDTH = 8)
       mode 0: Sobel          mode 1: Sobel → dilation      mode 2/3: Sobel → erosion
  ─▶ dma_out_fifo ─▶ dma_wdata = {8'd0, Y, Y, Y} ─▶ DMA ch3 (S2MM, 32-bit)
```

- The accelerator processes **grayscale only**. Feed it a grayscale frame: either the camera's HW grayscale output (`rgb_gray = 1`, buffer `CAM_START_ADDR`) or the software result in `GRAYSCALE_START_ADDR`.
- Output is binary edge data replicated into R/G/B so the display shows it directly.
- The wrapper resets the datapath after every output frame (`rst_after_each_frame`).
- `DMA_TRANSFER_LENGTH` parameter = `FRAME_WIDTH*FRAME_HEIGHT` (32-bit beats). Input length must include line-buffer flush data — see `dma-controller.md`.

## Registers (AXI slave A, `EXAMPLE_AXI4_SLV` + offset)

| Offset | Name | R/W | Meaning |
|---|---|---|---|
| 0x00 | `sobel_thresh_val` | W | 8-bit threshold, reset 100 (`SOBEL_THRESH`); firmware writes 100 |
| 0x04 | `hw_accel_mode` | W | 0 Sobel, 1 Sobel+dilation, 2 Sobel+erosion |
| 0x08 | `hw_accel_dma_init_done` | W | Pulse 1→0 after starting ch 3/4 to arm the output writer |
| 0x0C | `32'hABCD_1234` | R | Read-path check |
| 0x10 | `debug_hw_accel_fifo_status` | R | FIFO flags (4 bits) |
| 0x14 | `debug_dma_in_fifo_wcount` | R | |
| 0x18 | `debug_dma_out_fifo_rcount` | R | |
| 0x1C | `debug_dma_out_status` (header only) | R | Not decoded in RTL — reads 0 (see "Known discrepancies") |

## Clocks

Datapath on the accelerator clock (T120 `axi_clk`, Titanium `i_systemClk`/`i_soc_clk`); register port on the SoC clock. `sobel_thresh_val` and `hw_accel_mode` are double-synchronised into the datapath clock.

## Adding your own accelerator

1. Reuse `hw_accel_wrapper.v` (keep its ports and the DMA FIFO handshake); replace or extend `hw_accel.v`.
2. Append new registers after the existing ones in `hw_accel_wrapper.v` (`axi_slave_waddr[5:2]` decode), then add the offset to `axi4_hw_accel.h`, then use it in `main.c` — never renumber.
3. If your operator has its own pipeline/line-buffer latency, add a matching DMA input-length formula in the `_demo` apps and document it here.
4. Run `efinity-rtl-lint` and a build; report resource changes only from a real build.

## Known discrepancies (report, don't fix)

- `axi4_hw_accel.h` (single-cam branch) defines `EXAMPLE_AXI4_SLV_REG7_OFFSET` = `debug_dma_out_status`, but `hw_accel_wrapper.v` has no case for address 7; a read returns 0.

---

## Dual camera (`cam_dual`)

### Files

| File | Role |
|---|---|
| `source/hw_accel/hw_accel_axi4.v` | AXI4 slave A → register port (`axi_interrupt` tied 0) |
| `source/hw_accel/hw_accel_wrapper_dual_cam.v` | Register decode, CDC, two input FIFOs (`u_dma1_in_fifo`, `u_dma2_in_fifo`), output FIFO, per-frame reset |
| `source/hw_accel/hw_accel_dual_cam.v` | Merger: cam-2 4× downscale, merge, Sobel, processed/passthrough select |
| `ip/hw_accel_dual_cam_fifo` | Buffer for the downscaled overlay pixels |
| `hw_accel_sobel_edge_detection.v`, `hw_accel_line_buffer.v` | Sobel 3×3 |

Camera-side processing (gain, demosaic, crop, optional grayscale) is per camera in `cam_picam_v2` (`camera-subsystem.md`). Firmware does no pixel processing in the dual apps.

### Data path

```
DMA ch4 (cam source 1, 32-bit) ─▶ dma1_in_fifo ─┐  pixel = dma_rdata[23:0] (RGB888, INT_DATA_WIDTH = 24)
DMA ch5 (cam source 2, 32-bit) ─▶ dma2_in_fifo ─┤
                                                ▼
   hw_accel_dual_cam:
     stage 1  merge per hw_accel_mode2
              0 = left half of source 1 | right half of source 2
              1 = source 1 full frame + source 2 downscaled 4× (nearest neighbour) as overlay
                  at x = W - W/4 - 50 … W - 50, y = 50 … 50 + H/4
     stage 2  Sobel on the merged frame (8-bit), plus a delay-matched passthrough copy
     stage 3  per-region select by hw_accel_mode
  ─▶ dma_out_fifo ─▶ dma_wdata = {8'd0, RGB} ─▶ DMA ch3 (S2MM) ─▶ HW_ACCEL_START_ADDR
```

`hw_accel_mode` (processing) picks, per region, passthrough or Sobel:

| Mode | Source 1 region | Source 2 region |
|---|---|---|
| 0 | passthrough | passthrough |
| 1 | passthrough | Sobel |
| 2 | Sobel | passthrough |
| 3 | Sobel | Sobel |

"Region" = left/right half for `mode2 = 0`, main/overlay window for `mode2 = 1`. Which camera is "source 1" is chosen by firmware through the DMA input addresses (ch 4 / ch 5), not by RTL.

### Registers (AXI slave A, `EXAMPLE_AXI4_SLV` + offset, `addr[5:2]`)

| Offset | Name | R/W | Meaning |
|---|---|---|---|
| 0x00 | `sobel_thresh_val` | W | 8-bit, reset 100 |
| 0x04 | `hw_accel_mode` | W | processing mode 0–3 (table above) |
| 0x08 | `hw_accel_mode2` | W | 0 left/right, 1 main + overlay |
| 0x0C | `hw_accel_dma_init_done` | W | pulse after starting ch 3/4/5 |
| 0x10 | `32'hABCD_1234` | R | read-path check |
| 0x14 | `debug_hw_accel_fifo_status` | R | 8 bits of FIFO flags |
| 0x18 | `debug_dma1_in_fifo_wcount` | R | |
| 0x1C | `debug_dma2_in_fifo_wcount` | R | |
| 0x20 | `debug_dma_out_fifo_rcount` | R | |
| 0x24 | `debug_dual_cam_scaling_fifo_wcount` | R | overlay FIFO |
| 0x28 | `debug_dual_cam_scaling_fifo_rcount` | R | |

Offsets differ from the single-camera accelerator (`axi4_hw_accel.h` switches on `DUAL_CAM`). Never renumber; append.

### Constraints and pitfalls

- Overlay geometry must satisfy `X_OFFSET_INSERT_START + W/4 ≤ W` and `Y_OFFSET_INSERT_START + H/4 ≤ H` (comments in `hw_accel_dual_cam.v`).
- Both input channels must deliver `(W*H + W + 1)*4` bytes, even in passthrough modes, because Sobel line buffers are always in the path.
- Sobel works best on grayscale camera output (`rgb_gray = 1`); demo modes `d`/`e` set it for both cameras.
- Clocks: datapath `axi_clk`, registers `soc_clk`; settings are double-synchronised.

### Extending

Reuse `hw_accel_wrapper_dual_cam.v` (two-input FIFO handshake, register block) and change `hw_accel_dual_cam.v`. Append registers → `axi4_hw_accel.h` `DUAL_CAM` branch → `main.c`. Add any new DMA length formula to the `_demo` app and to `dma-configuration.md`.
