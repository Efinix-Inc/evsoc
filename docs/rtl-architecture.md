# RTL architecture

> Covers both designs: the single-camera ISP design (`cam_single/`, all boards) first, then [Dual camera](#dual-camera-cam_dual) (`cam_dual/`, T120 only), which lists only what differs.

Read this first before touching any RTL in `cam_single/` or `cam_dual/`. It names every block, where it lives, and how blocks connect. Details per block are in the sibling docs.

## Project folders

| Folder | Device | Memory | Camera RX | Display | Output size (`FRAME_*`) |
|---|---|---|---|---|---|
| `T120F324_1280_720` | Trion T120F324 | DDR3 (hard controller, 2 AXI ports) | Hard MIPI RX (`mipi_rx_inst1`) | LVDS → HDMI bridge | 1280×720 |
| `T120F324_640_480` | Trion T120F324 | same | same | same | 640×480 |
| `T120F576_1280_720` | Trion T120F576 | same | same | same | 1280×720 |
| `T120F576_640_480` | Trion T120F576 | same | same | same | 640×480 |
| `Ti60F225_dsi` | Titanium Ti60F225 | HyperRAM (`ip/hbram`) | Soft CSI-2 RX (`ip/csi2_rx_cam`) | MIPI DSI panel (`ip/dsi_tx_display`) | 540×540 (shown 2× upscaled) |
| `Ti125F225_hdmi` | Titanium Ti125F225 | DDR3L (soft `ip/efx_ddr3_controller_v2`) | Soft CSI-2 RX (`ip/csi2_rx_cam`) | ADV7511 HDMI (YUV) | 1920×1080 (selectable) |
| `Ti180J484_hdmi` | Titanium Ti180J484 | Hard DDR controller `ddr_inst` (2×512-bit AXI) | Hard D-PHY + `ip/csi2_hard_mipi_rx` | ADV7511 HDMI (YUV) | 1920×1080 (selectable) |

Camera input is always 1920×1080 RAW10 (`MIPI_FRAME_WIDTH/HEIGHT`).

## Module hierarchy (T120 reference; Titanium differences below)

```
edge_vision_soc                         edge_vision_soc.v
├── ddr_reset_seq        u_ddr_reset    ip/ddr_reset_seq         (T120 only)
├── SapphireSoc          u_soc          ip/SapphireSoc           (generated — not in repo)
├── cam_picam_v2         u_cam          source/cam/cam_picam_v2.v
│   ├── cam_rgb_gain, cam_pixel_remap_fifo (IP), cam_line_buffer, cam_raw_to_rgb
│   ├── cam_crop  | cam_scaling ×6 + cam_scaler_fifo   (CROP_SCALE = 0 | 1)
│   ├── cam_rgb2gray
│   └── cam_dma_fifo (IP)
├── cam_picam_v2         u_cam2         (instantiated even in SINGLE_CAM — see "Known gaps")
├── display_lvds         u_display      source/display/lvds/display_lvds.v
├── common_apb3          u_apb3_cam_display  source/common/common_apb3.v   (`else` of DUAL_CAM)
├── dma                  u_dma          ip/dma                   (6-channel DMA controller IP)
├── hw_accel_axi4        u_hw_accel_axi4     source/hw_accel/hw_accel_axi4.v
└── hw_accel_wrapper     u_hw_accel_wrapper  source/hw_accel/hw_accel_wrapper.v
    ├── hw_accel_dma_in_fifo / hw_accel_dma_out_fifo (IP)
    └── hw_accel → hw_accel_sobel_edge_detection, hw_accel_binary_dilation, hw_accel_binary_erosion, hw_accel_line_buffer
```

`source/source.f` is the RTL file list the project `.xml` pulls in; generated IP top files are listed directly in the `.xml`.

### Titanium differences

- **Ti60F225_dsi:** `common_reset`, `csi2_rx_cam` (u_csi2_rx_cam), `cam_picam_v2` (Ti60 variant: fixed crop 1080×1080 then `scale_down_2x_nn` → 540×540), `panel_config` + `display_dsi` + `dsi_tx_display`, `hbram`, `axi_interconnect` (SoC + DMA → HyperRAM) and `axi_full_to_half_duplex` (`source/axi/`). SoC instance is `u_risc_v`.
- **Ti125F225_hdmi:** `axi_full_to_half_duplex` + `efx_ddr3_controller_v2` (u_ddr3) for DDR3L, `common_reset`, `csi2_rx_cam`, `display_hdmi_adv7511_config` + `display_hdmi_yuv`, `common_debouncer`.
- **Ti180J484_hdmi:** `common_ti180_ddr_config` (DDR config/AXI ID mapping), `cam_csi_rx_controllers` (wraps `csi2_hard_mipi_rx`), `display_hdmi_adv7511_config` + `display_hdmi_yuv`, `common_debouncer`.
- Titanium DMA uses 5 channels (channel 1 tied off); T120 uses 6. See `dma-controller.md`.

## Bus and data-path topology

```
                 ┌──────────── SapphireSoc (RV32) ────────────┐
  UART, SPI ◀────┤ APB peripherals    APB slave 0 ─▶ common_apb3 (camera/display regs)
  I2C ◀──────────┤                    APB slave 1 ─▶ dma ctrl (APB3)
                 │                    AXI slave A ─▶ hw_accel_axi4 ─▶ hw_accel_wrapper regs
                 │ userInterruptA ◀── |dma_interrupts
                 │ DDR/mem port  ─────────────────────────────▶ external memory (CPU side)
                 └─────────────────────────────────────────────┘
  MIPI RX ─▶ cam_picam_v2 ─AXIS 64b─▶ DMA ch0 (S2MM) ─┐
                                                      ├─▶ DMA memory port ─▶ external memory
  display ◀─AXIS 64b─ DMA ch2 (MM2S) ◀────────────────┤
  hw_accel ◀─AXIS 32b─ DMA ch4 (MM2S) ◀───────────────┤
  hw_accel ─AXIS 32b─▶ DMA ch3 (S2MM) ────────────────┘
```

- T120: CPU uses DDR port A (128-bit), DMA uses DDR port B (256-bit).
- Ti180: CPU uses DDR AXI0, DMA uses DDR AXI1 (both 512-bit, `AXI_0/1_DATA_WIDTH`).
- Ti60: SoC and DMA share HyperRAM through `axi_interconnect`.
- Ti125: SoC AXI4 master → `axi_full_to_half_duplex` (`MAX_OUTSTANDING_RD` must stay 1, DDR3 controller RLAST issue) → `efx_ddr3_controller_v2`.

## Clock domains (summary)

| Role | T120 net | Ti60 net | Ti125 / Ti180 net |
|---|---|---|---|
| SoC / AXI slave / accel regs | `soc_clk` | `i_systemClk` | `i_soc_clk` |
| SoC memory port | `axi_clk` | `i_hbramClk` | `i_axi0_mem_clk` |
| DMA core | `dma_clk` | `i_hbramClk` | Ti125 `i_sys_clk`, Ti180 `i_axi0_mem_clk` |
| DMA control (APB) | `soc_clk` | `peripheralClk` | `peripheralClk` |
| Camera pixel | `mipi_pclk` | `i_mipi_rx_pclk` | `i_pixel_clk` |
| Display pixel | `tx_slowclk` | `i_sysclk_div_2` | `w_hdmi_clk` (one of the `i_hdmi_clk_*` inputs) |
| Accelerator datapath | `axi_clk` | `i_systemClk` | `i_soc_clk` |

Frequencies: read `edge_vision_soc.sdc` (`create_clock -period`) and `edge_vision_soc.peri.xml`; do not assume them. All clocks are declared exclusive in `set_clock_groups`, so every crossing must go through a dual-clock FIFO or synchronizer (the DMA IP and the `*_fifo` IPs do this).

## Where to go next

- Top-level ports, resets, PLL locks: `top-level-design.md`
- Camera path: `camera-subsystem.md`
- DMA: `dma-controller.md`
- Display: `display-subsystem.md`
- Accelerator: `image-processing.md`
- Register maps and HW/SW contracts: `hw-sw-integration.md`

## Known gaps (report, don't fix unless asked)

- In the four T120 single-camera tops, `u_cam2` and the `mipi_rx_inst2_*` ports are instantiated unconditionally, but the single-camera `peri.xml` has no `mipi_rx_inst2` block. The second camera path is unconnected in hardware.

---

## Dual camera (`cam_dual`)

Two Raspberry Pi cameras are captured into memory, then a dual-input accelerator merges them (left/right halves or main + downscaled overlay) with optional Sobel per source, and the merged frame is displayed. Trion T120 only.

### Project folders

| Folder | Device | `FRAME_*` | Differences from the other folder |
|---|---|---|---|
| `T120F324_1280_720_dualCam` | T120F324 | 1280×720 | — |
| `T120F576_1280_720_dualCam` | T120F576 | 1280×720 | pinout/`peri.xml`, `axi_clk_locked` PLL settings, `dma_clk` period (SDC 15.000 ns vs 15.714 ns), P&R seed, `BOARD_T120F576` in firmware |

RTL under `source/` and `edge_vision_soc.v` are identical between the two folders, and identical to `cam_single/T120F324_1280_720` except `evsoc_defines.v` (`DUAL_CAM` instead of `SINGLE_CAM`). `DUAL_CAM` switches the top to the dual-camera APB slave and accelerator wrapper.

### Module hierarchy

```
edge_vision_soc                              edge_vision_soc.v
├── ddr_reset_seq          u_ddr_reset       ip/ddr_reset_seq
├── SapphireSoc            u_soc             ip/SapphireSoc (generated; I2C0 cam1, I2C1 HDMI, I2C2 cam2)
├── cam_picam_v2           u_cam             camera 1 ← mipi_rx_inst1
├── cam_picam_v2           u_cam2            camera 2 ← mipi_rx_inst2
├── display_lvds           u_display
├── common_apb3_dualCam    u_apb3_cam_display  source/common/common_apb3_dualCam.v  (NUM_REG = 9)
├── dma                    u_dma             6 channels (0–5 all used)
├── hw_accel_axi4          u_hw_accel_axi4
└── hw_accel_wrapper_dual_cam u_hw_accel_wrapper  source/hw_accel/hw_accel_wrapper_dual_cam.v
    ├── hw_accel_dma_in_fifo ×2 (u_dma1_in_fifo, u_dma2_in_fifo), hw_accel_dma_out_fifo
    └── hw_accel_dual_cam  → ip/hw_accel_dual_cam_fifo (overlay scaling FIFO), hw_accel_sobel_edge_detection, line buffers
```

Not instantiated here (leave alone): `common_apb3.v`, `hw_accel_wrapper.v`, `hw_accel.v`, dilation/erosion modules.

### Data path

```
Cam1 ─MIPI RX1─▶ u_cam  ─▶ DMA ch0 S2MM ─▶ CAM1_START_ADDR ─▶ DMA ch4 MM2S ─┐
Cam2 ─MIPI RX2─▶ u_cam2 ─▶ DMA ch1 S2MM ─▶ CAM2_START_ADDR ─▶ DMA ch5 MM2S ─┤
                                                                            ▼
                                     hw_accel_wrapper_dual_cam (merge + Sobel)
                                                                            │
                     display ◀─ DMA ch2 MM2S ◀─ HW_ACCEL_START_ADDR ◀─ DMA ch3 S2MM
```

### Buses, clocks, resets

Same as single-camera T120 (see above and `top-level-design.md`): APB slave 0 = camera/display regs, APB slave 1 = DMA, AXI slave A = accelerator; CPU on DDR port A, DMA on DDR port B. Both cameras run on `mipi_pclk`, accelerator on `axi_clk`, display on `tx_slowclk`, DMA core on `dma_clk`, SoC on `soc_clk`. One `mipi_rst` (APB reg 0) resets both camera pipelines.

### Where to go next

`top-level-design.md` · `camera-subsystem.md` · `dma-controller.md` · `display-subsystem.md` · `image-processing.md` · `hw-sw-integration.md`
