# Camera configuration (firmware)

> Covers both designs: the single-camera ISP design (`cam_single/`, all boards) first, then [Dual camera](#dual-camera-cam_dual) (`cam_dual/`, T120 only), which lists only what differs.

## Bring-up sequence in `main.c`

| Board | Steps |
|---|---|
| T120, Ti125, Ti180 (`HAS_MIPI_RST`) | `Set_MipiRst(1); Set_MipiRst(0);` (APB reg 1 bit 0 → resets the RTL video pipeline) → T120: `hdmi_i2c_init(I2C_CTRL_HDMI); hdmi_init();` → `cam0_init(I2C_CTRL_CAM0)` |
| Ti60 (`HAS_DSI`) | APB reg 1 = `0x0` (camera held in reset), wait 100 µs → `0x2` (`enable_cam`, releases `o_cam_rstn`), wait 10 ms → `cam0_init()` → `0x3` (config done) |

## Auto-detection (`driver/camera.c`)

`camera_init()` runs `mipi_i2c_init()` then probes each entry of `supportedCamera[]` with an I2C start + address byte:

| 7-bit addr | Sensor | Init | Start stream | Default gain `{ena,R,G,B}` |
|---|---|---|---|---|
| `0x10` | IMX219 (PiCam v2) | `PiCam_init` | — | `{1,5,3,4}` |
| `0x1A` | IMX708 (PiCam v3) | `PiCamV3_Init` | `PiCamV3_StartStreaming` | `{1,5,3,7}` |

It prints `Camera0 detected: <name> (addr: 0x..)` or `cam0 detected: None` on UART — use that line to verify the camera. After init it calls `Set_RGBGain(camSlot, …)`, which writes APB reg 0 (`rgb_control`): bit 0 enable, R [6:4], G [10:8], B [14:12].

To add a sensor: add a row to `supportedCamera[]` and a driver file; the sensor must output 1920×1080 RAW10 on 2 lanes (RTL filters data type `0x2B`).

## Resolution

| Setting | Where | Value |
|---|---|---|
| Sensor output size | `PiCam_init()`: `PiCam_Output_Size(i2c, 1920, 1080)`; IMX708 driver fixed | 1920×1080 — must equal `MIPI_FRAME_WIDTH/HEIGHT` in `evsoc_defines.v` |
| Sensor window | `PiCam_Output_activePixel(i2c, 680, 2599, 692, 1771)` | centre of the IMX219 array |
| Lanes / format | `CSI_LANE_MODE = 0x01` (2 lanes), `CSI_DATA_FORMAT_A = 0x0A0A` (RAW10) | must match RTL (`LANES = 2'b01`, type `0x2B`) |
| Stored/displayed size | `board_config.h` `FRAME_WIDTH/HEIGHT` | must equal RTL `FRAME_*` |

Keep the sensor at 1920×1080: either camera may be plugged in and IMX708 supports no other size here. Output size is changed only via `FRAME_*` (RTL crops top-left). README FAQ 4 mentions the commented `PiCam_Output_Size(…1280, 720)` lines — do not use them.

## Runtime controls (APB, after init)

| Action | Write |
|---|---|
| RGB vs grayscale output | reg 3 (`rgb_gray`) = 0 / 1 |
| Capture one frame | pulse reg 2 bit 0 |
| Capture continuously | set reg 2 bit 1 |
| Arm camera DMA writer | pulse reg 4 (after starting DMA ch 0) |
| Read measured FPS | reg 12 (`frames_per_second`) |

## Troubleshooting

- `None` detected or assertion error: cable orientation, power (README "Supported Cameras").
- Detected but black display: read APB reg 6 (FIFO flags) and reg 11 (`debug_cam_dma_status`); check reg 12 FPS is non-zero.
- Wrong colours: adjust gain array / `Set_RGBGain`.

---

## Dual camera (`cam_dual`)

### Bring-up

```c
Set_MipiRst(1); Set_MipiRst(0);          // APB reg 0: reset both camera pipelines
hdmi_i2c_init(I2C_CTRL_HDMI); hdmi_init();
cam0_init(I2C_CTRL_CAM0);                // camera 1, SYSTEM_I2C_0
cam1_init(I2C_CTRL_CAM1);                // camera 2, SYSTEM_I2C_2
```

Each call auto-detects the sensor (IMX219 at `0x10`, IMX708 at `0x1A`), runs its init (and stream start for IMX708), then `Set_RGBGain(camSlot, …)` writes that camera's `rgb_control` (reg 1 or reg 5). The two cameras may be different models. UART shows `Camera0 detected: …` and `Camera1 detected: …` (or `camN detected: None`).

Details of the detection table, sensor size, lanes and RAW10 format: the single-camera sections above — identical here.

### Resolution

Both sensors must output 1920×1080 RAW10 on 2 lanes (`MIPI_FRAME_*`). Stored size is `FRAME_WIDTH×FRAME_HEIGHT` = 1280×720 for both, top-left crop.

### Runtime controls

| Action | Cam 1 | Cam 2 |
|---|---|---|
| RGB / grayscale | reg 3 = 0 / 1 | reg 7 = 0 / 1 |
| Arm DMA writer (after starting its S2MM) | pulse reg 4 | pulse reg 8 |
| Capture one frame | pulse reg 2 bit 0 | pulse reg 6 bit 0 |
| Continuous capture | reg 2 bit 1 | reg 6 bit 1 |
| FPS | read reg 13 | read reg 17 |

### Troubleshooting

- One camera `None`: check that camera's ribbon/I2C; the other keeps working, but the merge will contain a stale or empty half.
- Picture from only one side: read regs 14–16 / 18–20 (per-camera DMA counters and status) and reg 10 (FIFO flags); show `CAM1_START_ADDR` / `CAM2_START_ADDR` directly using the commented display lines in `evsoc_dualCam/main.c`.
