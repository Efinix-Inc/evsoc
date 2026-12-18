# Display subsystem

> Covers both designs: the single-camera ISP design (`cam_single/`, all boards) first, then [Dual camera](#dual-camera-cam_dual) (`cam_dual/`, T120 only), which lists only what differs.

Reads a frame from memory through DMA channel 2 (MM2S, 64-bit = 2 pixels per beat) and drives the board's video output. There is no frame-buffer logic in RTL: the "frame buffer" is whatever memory address firmware points channel 2 at (`CAM_START_ADDR`, `GRAYSCALE_START_ADDR` or `SOBEL_START_ADDR`).

## Per-board implementation

| Board | Modules (`source/display/…`) | Output | Pixel clock | Timing set by |
|---|---|---|---|---|
| T120 | `lvds/display_lvds.v` + `ip/display_dma_fifo` | 8 LVDS data pairs + clock (`lvds_1a..2d_DATA`, `lvds_clk`) to an external LVDS→HDMI bridge | `tx_slowclk` (LVDS serialiser fast clock `tx_fastclk`) | `DISPLAY_MODE` string (`"640x480_60Hz"`, `"1280x720_60Hz"`; module also has `"1920x1080_60Hz"`) |
| Ti60 | `dsi/display_dsi.v`, `dsi/vga_gen.v`, `dsi/panel_config.v` + `dsi_panel_1080p_reg.mem`, `ip/dsi_tx_display` | MIPI DSI to a 1080×1920 panel | `i_sysclk_div_2` | `display_dsi` localparams (`DISPLAY_PANEL = "dsi_panel_1080p"`) |
| Ti125, Ti180 | `hdmi/display_hdmi_yuv.sv` (+ `display_hdmi_vga_gen_v2`, `display_hdmi_rgb_to_yuv`, `display_hdmi_data_unpack`, `display_hdmi_dual_clock_fifo`, `mif_yuv/*.mem`), `hdmi/display_hdmi_adv7511_config.v` (+ `display_hdmi_adv7511_reg.mem`, `display_hdmi_i2c_*`) | 16-bit YUV + HS/VS/DE to ADV7511 HDMI transmitter | `w_hdmi_clk` | `VIDEO_*` localparams chosen by the resolution define in `evsoc_defines.v` |

## Behaviour

- **T120 `display_lvds`:** fixed timing tables keyed by `DISPLAY_MODE` (values are in half-pixel units, 2PPC). Reads the DMA FIFO only inside the active window. The HDMI bridge on the board is configured by **firmware** over I2C 1 (`hdmi_driver.c`, `hdmi_init()`).
- **Ti60 `display_dsi`:** DMA data is 540×540; it is scaled up 2× (nearest neighbour) to 1080×1080 and placed on the 1080×1920 panel; pixels outside the DMA frame are white. `panel_config` sends the panel init sequence from `dsi_panel_1080p_reg.mem` at reset (no firmware involvement).
- **Ti125/Ti180 `display_hdmi_yuv`:** waits until the DMA FIFO reaches partial-empty once, then aligns reading to VSYNC; RGB is converted to YUV422 in RTL. `display_hdmi_adv7511_config` programs the ADV7511 over its own I2C at reset (no firmware involvement).

## Frame data format

Input: `{8'd0,B1,G1,R1,8'd0,B0,G0,R0}` per 64-bit beat (same as the camera writes). `display_dma_rkeep` must be all-ones; that is why buffers must start on an 8-byte boundary.

## Changing the output resolution

Only these places (see root `AGENTS.md` §4):

1. `evsoc_defines.v`: T120 `FRAME_*` + `DISPLAY_MODE`; Ti125/Ti180 uncomment exactly one resolution define; Ti60 is fixed at 540×540 by the DSI design.
2. Ti125/Ti180: `hdmi_yuv_clk` output clock in `edge_vision_soc.peri.xml` (comment in `evsoc_defines.v` lists which PLL output per resolution).
3. T120: the LVDS PLL (`tx_slowclk`/`tx_fastclk`) differs between the 640×480 and 1280×720 projects — compare the two project folders' `peri.xml`/SDC; do not compute new values.
4. `FRAME_WIDTH/HEIGHT` in every app's `board_config.h`.

## Status / debug

`debug_display_dma_fifo_overflow/underflow` (in APB reg 6 `debug_fifo_status`) and display FIFO read/write counters (APB regs 9/10). Underflow at start-up is expected until the first DMA frame arrives.

## Known discrepancies (report, don't fix)

- Ti125 uses `i_sys_clk_25mhz` for 640×480 (comment: "Ti180: i_hdmi_clk_25p25MHz"); its `evsoc_defines.v` comment still names `i_hdmi_clk_25p25MHz`.
- `evsoc_defines.v` (Ti125/Ti180) says to change `FRAME_*` in "main.cc"; the real place is `board_config.h`.

---

## Dual camera (`cam_dual`)

Same `source/display/lvds/display_lvds.v` + `ip/display_dma_fifo` as the T120 single-camera design (see above): 1280×720 60 Hz (`DISPLAY_MODE "1280x720_60Hz"`), LVDS to the on-board LVDS→HDMI bridge, pixel clock `tx_slowclk`, data from DMA ch 2 (64-bit, 2 pixels/beat, `{0,B,G,R}` per pixel).

### Dual-specific points

- The frame buffer shown is normally the merged output at `HW_ACCEL_START_ADDR` (`0x03000000`). `evsoc_dualCam/main.c` keeps commented alternatives to show `CAM1_START_ADDR` or `CAM2_START_ADDR` directly — use them to check each camera on its own.
- `evsoc_dualCam` starts the display DMA once with self-restart (`dmasg_direct_start(..., 1)`).
- The HDMI bridge is configured by firmware over I2C 1 (`hdmi_i2c_init(I2C_CTRL_HDMI); hdmi_init();`).
- Display FIFO status: APB reg 10 bits 1:0, counters in regs 11/12.

### Changing resolution

Both cameras and the merger are parameterised by `FRAME_WIDTH/HEIGHT`, but only 1280×720 dual-camera projects are provided. A change touches `evsoc_defines.v` (`FRAME_*`, `DISPLAY_MODE`), the LVDS PLL in `peri.xml` (copy values from a `cam_single` 640×480 T120 project; don't compute), every app's `board_config.h`, and the overlay geometry in `hw_accel_dual_cam.v` (overlay = `FRAME/4`, inset 50 px). Check that three `W*H*4` buffers still fit and don't overlap.
