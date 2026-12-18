# Hardware/software integration

> Covers both designs: the single-camera ISP design (`cam_single/`, all boards) first, then [Dual camera](#dual-camera-cam_dual) (`cam_dual/`, T120 only), which lists only what differs.

RTL and firmware are built separately; nothing warns when they drift. This page lists every contract between them and where each side lives.

## 1. Register map — APB slave 0 (`common_apb3.v` ↔ `apb3_cam.h`)

Base `EXAMPLE_APB3_SLV` = `IO_APB_SLAVE_0_INPUT`. Decode `PADDR[6:2]`, `NUM_REG = 5` writable registers.

| Offset | Reg | Dir | RTL signal | Header comment |
|---|---|---|---|---|
| 0x00 | 0 | W | `rgb_control[15:0]` (bit 0 enable, R[6:4], G[10:8], B[14:12]) | rgb gain control |
| 0x04 | 1 | W | bit 0 `mipi_rstn` (pipeline reset, `Set_MipiRst`), bit 1 `enable_cam` (Ti60 camera reset release) | "cam_confdone" |
| 0x08 | 2 | W | bit 0 `trigger_capture_frame`, bit 1 `continuous_capture_frame` | trigger_capture_frame |
| 0x0C | 3 | W | `rgb_gray` | rgb_gray |
| 0x10 | 4 | W | `cam_dma_init_done` | cam_dma_init_done |
| 0x14 | 5 | R | `32'hABCD_5678` | read-path check |
| 0x18 | 6 | R | `debug_fifo_status` = {…, scaler uf/of, remap uf/of, cam DMA uf/of, display DMA uf/of} | |
| 0x1C | 7 | R | `debug_cam_dma_fifo_rcount` | |
| 0x20 | 8 | R | `debug_cam_dma_fifo_wcount` | |
| 0x24 | 9 | R | `debug_display_dma_fifo_rcount` | |
| 0x28 | 10 | R | `debug_display_dma_fifo_wcount` | |
| 0x2C | 11 | R | `debug_cam_dma_status` = {fifo_empty, cam_dma_write, cam_dma_wready} | |
| 0x30 | 12 | R | `frames_per_second` | |
| 0x34 | 13 | R | `{30'd0, select_demo_mode}` = DIP switches | |

## 2. Register map — AXI slave A (`hw_accel_wrapper.v` ↔ `axi4_hw_accel.h`)

See `image-processing.md`. Base `EXAMPLE_AXI4_SLV` = `SYSTEM_AXI_A_BMB`; decode `addr[5:2]`.

## 3. DMA contract (`dma` IP ↔ `dmasg_config.h`, `main.c`)

| Item | RTL | Firmware |
|---|---|---|
| Channel numbers | `datN_*` wiring in `edge_vision_soc.v` | `DMASG_*_CHANNEL` |
| Camera frame | `DMA_TRANSFER_LENGTH = W*H/2` (64-bit beats) | `(W*H)*4` bytes |
| Accel output | `DMA_TRANSFER_LENGTH = W*H` (32-bit beats) | `(W*H)*4` bytes |
| Accel input | line-buffer depth per `hw_accel_mode` | `(W*H + W + 1)*4` or `(W*H + 2W + 2)*4` |
| Arm order | writer waits for `*_dma_init_done` rising edge | start DMA first, then pulse init_done, then trigger |
| Interrupt | `|dma_interrupts` → `userInterruptA` | `PLIC_DMASG_CHANNEL` |

## 4. Resolution contract

| Value | RTL | Firmware | Sensor |
|---|---|---|---|
| Camera input 1920×1080 | `MIPI_FRAME_WIDTH/HEIGHT` (`evsoc_defines.v`) | — | `PiCam_Output_Size(…,1920,1080)`; IMX708 fixed |
| Output/processing size | `FRAME_WIDTH/HEIGHT` (`evsoc_defines.v`; Ti125/Ti180 via resolution define) | `FRAME_WIDTH/HEIGHT` in **every** app's `board_config.h` (incl. `_sim`, `evsoc_selfCheck`) | — |
| Display timing | `DISPLAY_MODE` / `VIDEO_*` | — | — |
| Display clock | `peri.xml` (`hdmi_yuv_clk` on Ti125/Ti180; LVDS PLL on T120) | — | — |

## 5. Memory contract

- Frame buffers (`board_config.h`) must lie inside `SYSTEM_DDR_BMB`, above the program image, 8-byte aligned, `W*H*4` bytes each, non-overlapping.
- Pixel format `0x00BBGGRR` per 32-bit word, written by the camera, read by display and (R byte only) by the accelerator.
- Invalidate the D-cache after DMA writes (`data_cache_invalidate_all()`).

## 6. Build-configuration contract

| Item | RTL side | Firmware side |
|---|---|---|
| Board | project folder / device | `BOARD_*` in `board_config.h` |
| Single/dual camera | `SINGLE_CAM` in `evsoc_defines.v` | no `DUAL_CAM` in `board_config.h` |
| SoC config | `ip/SapphireSoc/settings.json` → `SapphireSoc.v` | same generation → `soc.h`/`bsp.h`/`dmasg.h`; rebuild both after regenerating |
| JTAG | `SOFT_TAP` define in top | `SOFT_TAP` in `settings.json` + matching OpenOCD cfg |

## 7. Change checklist

1. RTL change → headers → firmware (root `AGENTS.md` §5).
2. Every affected project folder and every app (`grep -rn` the symbol across `cam_single/*/`).
3. Rebuild bitstream and firmware; check timing report; flash.
4. Verify on UART (`Hello Efinix Edge Vision SoC`, camera detect line, selfCheck PASS); display remains unverified unless the user confirms.

## Known discrepancies (report, don't fix)

- APB reg 1 comment "cam_confdone" vs RTL bits `mipi_rstn` / `enable_cam`.
- `axi4_hw_accel.h` `REG7_OFFSET` (`debug_dma_out_status`) has no RTL decode.
- T120 single-cam tops instantiate `u_cam2` but `peri.xml` has no `mipi_rx_inst2`.

---

## Dual camera (`cam_dual`)

### 1. `DUAL_CAM` consistency

Defined in `evsoc_defines.v` **and** in every app's `board_config.h` (`evsoc_dualCam`, `_demo`, `evsoc_selfCheck`), or neither. A mismatch compiles fine but every APB/AXI offset is wrong.

### 2. APB slave 0 (`common_apb3_dualCam.v` ↔ `apb3_cam.h` `DUAL_CAM` branch)

Base `IO_APB_SLAVE_0_INPUT`, decode `PADDR[6:2]`, 9 writable registers.

| Offset | Reg | Dir | Signal |
|---|---|---|---|
| 0x00 | 0 | W | `mipi_rst` (both cameras) |
| 0x04 | 1 | W | `cam1_rgb_control` |
| 0x08 | 2 | W | bit 0 `cam1_trigger_capture_frame`, bit 1 `cam1_continuous_capture_frame` |
| 0x0C | 3 | W | `cam1_rgb_gray` |
| 0x10 | 4 | W | `cam1_dma_init_done` |
| 0x14 | 5 | W | `cam2_rgb_control` |
| 0x18 | 6 | W | bit 0 `cam2_trigger_capture_frame`, bit 1 `cam2_continuous_capture_frame` |
| 0x1C | 7 | W | `cam2_rgb_gray` |
| 0x20 | 8 | W | `cam2_dma_init_done` |
| 0x24 | 9 | R | `32'hABCD_5678` |
| 0x28 | 10 | R | `debug_fifo_status` (14 bits, see `camera-subsystem.md`) |
| 0x2C | 11 | R | `debug_display_dma_fifo_rcount` |
| 0x30 | 12 | R | `debug_display_dma_fifo_wcount` |
| 0x34 | 13 | R | `cam1_frames_per_second` |
| 0x38 | 14 | R | `debug_cam1_dma_fifo_rcount` |
| 0x3C | 15 | R | `debug_cam1_dma_fifo_wcount` |
| 0x40 | 16 | R | `debug_cam1_dma_status` |
| 0x44 | 17 | R | `cam2_frames_per_second` |
| 0x48 | 18 | R | `debug_cam2_dma_fifo_rcount` |
| 0x4C | 19 | R | `debug_cam2_dma_fifo_wcount` |
| 0x50 | 20 | R | `debug_cam2_dma_status` |

Layout differs from single-camera (e.g. `mipi_rst` is reg 0 here, reg 1 there). Use the macros, never raw numbers.

### 3. AXI slave A (`hw_accel_wrapper_dual_cam.v` ↔ `axi4_hw_accel.h` `DUAL_CAM` branch)

See `image-processing.md`: write regs 0–3, read regs 4–10. RTL and header agree for all 11 offsets.

### 4. DMA

| Item | RTL | Firmware |
|---|---|---|
| Channels 0–5 | `datN_*` in `edge_vision_soc.v` | `dmasg_config.h` |
| Camera frame (each) | `W*H/2` 64-bit beats | `W*H*4` bytes |
| Accel inputs (each) | Sobel line-buffer flush | `(W*H + W + 1)*4` bytes |
| Accel output | `W*H` 32-bit beats | `W*H*4` bytes |
| Arm order | writers wait for `*_dma_init_done` edge | start DMA → pulse init_done → pulse trigger |

### 5. Resolution and memory

| Value | RTL | Firmware |
|---|---|---|
| 1920×1080 camera input | `MIPI_FRAME_*` | sensor drivers (fixed) |
| 1280×720 processing/display | `FRAME_*`, `DISPLAY_MODE`, LVDS PLL | `FRAME_*` in all three apps' `board_config.h` |
| Overlay size/position | `hw_accel_dual_cam.v` localparams (W/4, 50 px inset) | — |
| Buffers | — | `CAM1/CAM2/HW_ACCEL_START_ADDR`, 8-byte aligned, `W*H*4` each |

### 6. Change checklist

1. RTL → headers → firmware; both dual project folders (they share RTL and firmware sources apart from board files).
2. If the change is in a block shared with single-camera (`cam_picam_v2.v`, `display_lvds.v`, `dma` wiring in the T120 top), check whether `cam_single/T120*` needs it too; leave other boards unchanged unless asked.
3. Rebuild bitstream + firmware, check timing, flash, verify UART banner, both camera-detect lines and the debug register dump. Display stays unverified unless the user confirms.
