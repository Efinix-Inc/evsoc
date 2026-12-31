---
name: evsoc-resolution
description: "Change the EVSoC output (processing and display) resolution consistently in RTL, pin/clock settings and every firmware app, per board. Use when the user wants 640x480, 1280x720 or 1920x1080 output, or the display shows a shifted or wrong-sized image after a resolution change."
---

# evsoc-resolution

Change the output resolution of an EVSoC project. The camera input always stays 1920x1080: either camera may be
connected and the PiCam v3 driver supports no other size. A smaller output is cropped from the top-left of the
camera image (`CROP_SCALE = 0`; Ti60 has no `CROP_SCALE`, see below), not scaled. Background: `docs/display-subsystem.md`, `docs/hw-sw-integration.md` §4.

## Per board
| Board | What you can change |
|---|---|
| Ti60 (`Ti60F225_dsi`) | Nothing: fixed at 540x540 (crop, 2x downscale, 2x upscale in the DSI display). Tell the user. |
| T120 (`T120F*_640_480`, `T120F*_1280_720`) | Switch between 640x480 and 1280x720 by starting from the sibling project, whose LVDS PLL already matches. Any other size needs new LVDS PLL values: ask the user, don't compute them. |
| Ti125, Ti180 (`*_hdmi`) | 1920x1080, 1280x720 or 640x480 with the defines below. |

## Steps
1. **`evsoc_defines.v`.**
   - T120: `FRAME_WIDTH`, `FRAME_HEIGHT` and `DISPLAY_MODE` (`"640x480_60Hz"` or `"1280x720_60Hz"`).
   - Ti125/Ti180: uncomment exactly one of `Full_HD_1920x1080_60Hz`, `HD_Ready_1280x720_60Hz`, `SD_640x480_60Hz`.
   - Never change `MIPI_FRAME_WIDTH/HEIGHT`.
2. **Display clock (`edge_vision_soc.peri.xml`).**
   - Ti125/Ti180: set the `hdmi_yuv_clk` output clock to the PLL output that the comment in `evsoc_defines.v`
     names for that resolution (skill efinity-interface). On Ti125, 640x480 uses `i_sys_clk_25mhz`, although the
     comment still names `i_hdmi_clk_25p25MHz` (a known discrepancy in `docs/display-subsystem.md`).
   - T120: compare `peri.xml` and the SDC with the sibling project folder; copy, never derive.
   - Report each pin/clock change as `setting: old -> new (hand-edited)` if not made in Interface Designer.
3. **Firmware.** Set `FRAME_WIDTH/HEIGHT` in `board_config.h` of **every** app in the project
   (`embedded_sw/SapphireSoc/software/standalone/*/src/board_config.h`, including `_sim` and
   `evsoc_selfCheck`). The `evsoc_defines.v` comment says `main.cc`; that is stale.
4. **DMA and buffers.** DMA lengths follow `FRAME_*`, so nothing else changes in the transfer calls. Check the
   frame buffers in `board_config.h` still fit: each needs `W*H*4` bytes, 8-byte aligned, no overlap
   (`docs/dma-configuration.md`).
5. **Build and check** (root `AGENTS.md` §3): rebuild the bitstream and every app you changed, then check timing.
   The display can't be checked by an agent: report it as unverified.

## Traps
- RTL `FRAME_*` and firmware `FRAME_*` are built separately and nothing warns when they differ: the image
  shifts or the DMA hangs.
- `sim/` ignores `evsoc_defines.v`; leave its timing values alone (root `AGENTS.md` §4).
- README FAQ 4 mentions commented `PiCam_Output_Size(..., 1280, 720)` lines: don't use them.
