# Camera subsystem

> Covers both designs: the single-camera ISP design (`cam_single/`, all boards) first, then [Dual camera](#dual-camera-cam_dual) (`cam_dual/`, T120 only), which lists only what differs.

Turns the MIPI CSI-2 RAW10 stream from a Raspberry Pi Camera v2 (IMX219) or v3 (IMX708) into RGB/grayscale pixels and streams one frame into memory through DMA channel 0.

## Files

| File | Role |
|---|---|
| `source/cam/cam_picam_v2.v` | Pre-processing top (all boards; Ti60 has its own variant) |
| `source/cam/cam_rgb_gain.v` | Per-channel RAW gain (from APB `rgb_control`) |
| `source/cam/cam_line_buffer.v`, `cam_raw_to_rgb.v` | Bayer demosaic (RAW → RGB) |
| `source/cam/cam_crop.v` | Crop to `FRAME_WIDTH×FRAME_HEIGHT` (`X_START`, `Y_START` = 0 → top-left) |
| `source/cam/cam_scaling.v` + `ip/cam_scaler_fifo` | Scale instead of crop (`CROP_SCALE=1`, T120/Ti125/Ti180) |
| `source/cam/scale_down_2x_nn.v` | Ti60 only: 2× nearest-neighbour downscale |
| `source/cam/cam_rgb2gray.v` | Optional grayscale |
| `ip/cam_pixel_remap_fifo`, `ip/cam_dma_fifo` | 4PPC→2PPC remap FIFO; output FIFO to DMA |
| `source/cam/cam_csi_rx_controllers.v` | Ti180: wraps `csi2_hard_mipi_rx` |
| `ip/csi2_rx_cam` | Ti60/Ti125: soft CSI-2 RX controller |

## Input interface

- **T120:** hard MIPI RX block. Top sets `LANES = 2'b01` (2 lanes), enables VC0 only, and feeds `DATA[63:0]`, `VALID`, `VSYNC[0]`, `HSYNC[0]`, `TYPE` into `cam_picam_v2`.
- **Ti180:** hard D-PHY (`mipi_dphy_rx_inst1_*`, 2 lanes, 16-bit per lane) → `csi2_hard_mipi_rx` → 4 pixels/clock, 8-bit each, re-packed into the 64-bit `mipi_cam_data` format (`w_mapped_raw_ata`).
- **Ti60/Ti125:** lane I/O → soft `csi2_rx_cam` IP → same 64-bit format.

Inside `cam_picam_v2` only RAW10 is accepted: `cam_valid = mipi_cam_valid && (mipi_cam_type == 6'h2B)`. It keeps `mipi_cam_data[39:0]` (4 pixels × 10 bit, 4PPC) and drops the 2 LSBs of each pixel (`cam_data8`).

## Pipeline

```
RAW10 4PPC ─▶ keep 8 MSBs ─▶ cam_rgb_gain ─▶ cam_pixel_remap_fifo (4PPC→2PPC)
  ─▶ cam_line_buffer + cam_raw_to_rgb (Bayer→RGB, 2PPC)
  ─▶ CROP_SCALE=0: cam_crop   |  CROP_SCALE=1: 6× cam_scaling (R/G/B × MSB/LSB pixel)
  ─▶ cam_rgb2gray (optional, rgb_gray) ─▶ cam_dma_fifo (48-bit, FWFT) ─▶ DMA ch0
```

- Default `CROP_SCALE(0)` in every top: the output is the top-left `FRAME_WIDTH×FRAME_HEIGHT` of the 1920×1080 input (README FAQ 6/7).
- **Ti60:** crop 1920×1080 → 1080×1080 centred (`X_START = (MIPI_FRAME_WIDTH-2*FRAME_WIDTH)/4`), then `scale_down_2x_nn` → 540×540. The display scales it back up 2×.
- Default gains when `rgb_control[0]=0`: R=6, G=5, B=6 (3-bit each).

## Pixel and memory format

Each 64-bit DMA beat carries 2 pixels; each pixel takes one 32-bit word in memory:

```
cam_dma_wdata = {8'd0, B1, G1, R1, 8'd0, B0, G0, R0}
```

So a frame is `FRAME_WIDTH × FRAME_HEIGHT × 4` bytes, and firmware reads it as `uint32_t` `0x00BBGGRR`. In grayscale mode R=G=B=Y. `DMA_TRANSFER_LENGTH` parameter = `FRAME_WIDTH*FRAME_HEIGHT/2` beats, used to assert `cam_dma_wlast`.

## Frame synchronisation and capture control

| Control (APB, see `hw-sw-integration.md`) | Effect in RTL |
|---|---|
| `cam_dma_init_done` (reg 4, pulse) | Rising edge arms `cam_dma_write`; cleared after `DMA_TRANSFER_LENGTH` beats |
| `trigger_capture_frame` (reg 2 bit 0, pulse) | Capture exactly one frame, starting at the next VSYNC falling edge |
| `continuous_capture_frame` (reg 2 bit 1) | Capture every frame |
| `rgb_gray` (reg 3) | 0 = RGB, 1 = grayscale |
| `rgb_control` (reg 0) | bit 0 enable custom gain, [6:4] R, [10:8] G, [14:12] B |

All controls are 2–3-flop synchronised into `mipi_pclk`. Firmware must start the S2MM DMA **before** pulsing `cam_dma_init_done` and the trigger.

## Clock domains

Whole pipeline runs on the camera pixel clock (`mipi_pclk` / `i_mipi_rx_pclk` / `i_pixel_clk`). `MIPI_PCLK_CLK_RATE` (default 100 MHz; Ti125/Ti180 pass `32'd100_000_000`) is only used by the FPS counter — keep it equal to the real pixel clock.

## Status / debug outputs

`frames_per_second` (counted over `MIPI_PCLK_CLK_RATE` cycles), sticky overflow/underflow flags for the remap, scaler and DMA FIFOs, DMA FIFO read/write beat counters and `debug_cam_dma_status = {fifo_empty, cam_dma_write, cam_dma_wready}`. All readable over APB; check them first when the picture is missing or torn.

## Firmware side

I2C camera bring-up is in `camera-configuration.md`. The sensor must output 1920×1080 RAW10 — changing it without changing `MIPI_FRAME_*` breaks the line/frame counters.

---

## Dual camera (`cam_dual`)

Two identical instances of `source/cam/cam_picam_v2.v` (`u_cam`, `u_cam2`). The module, pipeline, pixel format and debug outputs are exactly those in the single-camera sections above (T120 variant); this section lists only what is dual-specific.

### Instances

| | Camera 1 | Camera 2 |
|---|---|---|
| Instance | `u_cam` | `u_cam2` |
| MIPI RX | `mipi_rx_inst1_*` | `mipi_rx_inst2_*` |
| I2C (firmware) | `I2C_CTRL_CAM0` = `SYSTEM_I2C_0_IO_CTRL` | `I2C_CTRL_CAM1` = `SYSTEM_I2C_2_IO_CTRL` |
| DMA | ch 0 (`DMASG_CAM1_S2MM_CHANNEL`) | ch 1 (`DMASG_CAM2_S2MM_CHANNEL`) |
| Buffer | `CAM1_START_ADDR` (`0x01000000`) | `CAM2_START_ADDR` (`0x02000000`) |
| APB controls | regs 1–4 | regs 5–8 |
| Status | regs 13–16 | regs 17–20 |

Both run on the shared `mipi_pclk` with the same parameters: input 1920×1080 RAW10, output `FRAME_WIDTH×FRAME_HEIGHT` = 1280×720, `CROP_SCALE(0)` (top-left crop), `DMA_TRANSFER_LENGTH = W*H/2`.

### Per-camera controls

| Function | Cam 1 reg | Cam 2 reg |
|---|---|---|
| `rgb_control` (gain: bit 0 en, R[6:4], G[10:8], B[14:12]) | 1 (0x04) | 5 (0x14) |
| trigger (bit 0) / continuous (bit 1) | 2 (0x08) | 6 (0x18) |
| `rgb_gray` | 3 (0x0C) | 7 (0x1C) |
| `cam_dma_init_done` | 4 (0x10) | 8 (0x20) |

The two cameras free-run independently: frames are not genlocked. Firmware starts both S2MM channels, arms both, triggers both, and waits for both (`dmasg_busy` on ch 0 and ch 1) before merging, so each merged output uses the most recent complete frame from each camera.

### Shared reset

APB reg 0 bit 0 (`mipi_rst`, firmware `Set_MipiRst`) resets both pipelines and all DMA channels' stream side together.

### Debug

`debug_fifo_status` (APB reg 10) packs, from bit 13 down: cam1 scaler uf/of, cam2 scaler uf/of, cam1 remap uf/of, cam1 DMA uf/of, cam2 remap uf/of, cam2 DMA uf/of, display DMA uf/of. Per-camera FPS in regs 13 and 17.
