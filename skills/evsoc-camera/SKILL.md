---
name: evsoc-camera
description: "Add or change a camera sensor in EVSoC: driver, I2C auto-detection, gain, lanes and data format, and the RTL changes a different sensor format needs. Use when supporting a new MIPI CSI-2 sensor, changing camera settings, or when the UART shows 'cam0 detected: None'."
---

# evsoc-camera

Add a sensor to EVSoC or change how the camera is set up. The design supports Raspberry Pi Camera v2 (IMX219)
and v3 (IMX708), detected at boot. Background: `docs/camera-configuration.md` (firmware) and
`docs/camera-subsystem.md` (RTL).

## Decide the size of the change first
The RTL accepts **1920x1080 RAW10 on 2 lanes, CSI-2 data type `0x2B`**. Find the new sensor's mode from its
datasheet (ask the user for it; never guess register values).
- **Sensor can output exactly that:** firmware-only change (steps 1-4).
- **Anything else** (other size, RAW8/RAW12, 4 lanes, other data type): RTL changes as well (step 5). Say so
  and agree the scope with the user before editing.

## Steps
1. **Driver.** Add `driver/<Sensor>Driver.c/.h` next to `PiCamDriver.c` and `PiCamV3Driver.c`, with an init
   function and, if the sensor needs one, a start-streaming function. Reuse the I2C helpers the existing
   drivers use.
2. **Detection.** Add one row to `supportedCamera[]` in `driver/camera.c`:
   `{<7-bit addr> << 1, CAMERA_<TYPE>, "<name>", <init>, <start or NULL>, Set_RGBGain, {ena, R, G, B}}`, and the
   new `CAMERA_<TYPE>` in `camera.h`. The address must not clash with `0x10` or `0x1A`, which are probed
   in table order.
3. **Every copy.** `driver/` is copied into every app (`evsoc_*/src/driver/`) of every project folder, and the
   copies are identical. Apply the change to all of them, or to the apps the user names.
4. **Gain.** Start from the sensor's default in `supportedCamera[]` (`{1, 5, 3, 4}` IMX219, `{1, 5, 3, 7}` IMX708); `Set_RGBGain` writes APB reg 0 (`rgb_control`:
   bit 0 enable, R [6:4], G [10:8], B [14:12]). Tune it on the board with the user.
5. **RTL, only if the format differs** (`docs/camera-subsystem.md`): lane count (T120: `mipi_rx_inst1_LANES` in the
   top; Ti180: `CSI_RX_NUM_DATA_LANE` in the top and `NUM_DATA_LANE` of `ip/csi2_hard_mipi_rx`; Ti60 and Ti125:
   `NUM_DATA_LANE` of `ip/csi2_rx_cam`, because the top's `CSI_RX_NUM_DATA_LANE` is unused on Ti125; skill efinity-ip; on every board also the MIPI RX block in `peri.xml` with
   skill efinity-interface), the data-type filter
   (`mipi_cam_type == 6'h2B` in `cam_picam_v2.v`), pixel width handling, and `MIPI_FRAME_WIDTH/HEIGHT`. Keep the
   other sensors working, or tell the user which ones stop working.
6. **Check.** Build (root `AGENTS.md` §3) and flash. On the UART, expect `Camera0 detected: <name> (addr: 0x..)`
   after `Init Camera.....`. Image quality and colours can only be judged by the user.

## Troubleshooting
| UART / symptom | Check |
|---|---|
| `cam0 detected: None` or an assertion | Cable orientation and power (README "Supported Cameras"); I2C address; sensor reset (Ti60 releases it with APB reg 1 bit 1) |
| Detected, black display | APB reg 6 (FIFO flags), reg 11 (`debug_cam_dma_status`), reg 12 FPS non-zero |
| Wrong colours | Gain array / `Set_RGBGain`; Bayer order of the new sensor vs `cam_raw_to_rgb.v` |

## Traps
- Don't change the IMX219 output size: README FAQ 4's commented `PiCam_Output_Size(..., 1280, 720)` lines break
  the IMX708 case. Change the output size with skill evsoc-resolution instead.
- `cam_dual` has two camera paths (`I2C_CTRL_CAM0`/`CAM1`): see the "Dual camera" section of both docs.
