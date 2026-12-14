# HAL and drivers

> Covers both designs: the single-camera ISP design (`cam_single/`, all boards) first, then [Dual camera](#dual-camera-cam_dual) (`cam_dual/`, T120 only), which lists only what differs.

## Register-access HAL (hand-written, per app `src/`)

| File | Provides |
|---|---|
| `userDef.h` | Base-address aliases from `soc.h`: `EXAMPLE_APB3_SLV`, `DMASG_BASE`, `EXAMPLE_AXI4_SLV`, `PLIC_DMASG_CHANNEL`, `I2C_CTRL_CAM0/1`, `I2C_CTRL_HDMI`, `SPI` |
| `apb3_cam.h` | `EXAMPLE_APB3_SLV_REGn_OFFSET`, `EXAMPLE_APB3_REGW/REGR`, `example_register_read()`, `Set_RGBGain(camId, ena, R, G, B)`, `Set_MipiRst(rst)` |
| `axi4_hw_accel.h` | `EXAMPLE_AXI4_SLV_REGn_OFFSET` (accelerator); access with `write_u32` / `axi_slave_read32` |
| `dmasg_config.h` | Channel/port numbers `DMASG_*_CHANNEL`, `DMASG_*_PORT`; declares `dma_init`, `trap`, `crash` |
| `board_config.h` | `BOARD_*`, feature flags, `FRAME_WIDTH/HEIGHT`, buffer addresses |

Access is plain memory-mapped `write_u32(value, base + offset)` / `read_u32(base + offset)` (from the BSP `io.h`).

## Drivers

| Driver | Files | Notes |
|---|---|---|
| Camera dispatcher | `driver/camera.c/.h` | Probes I2C addresses from `supportedCamera[]` and calls the matching init; `cam0_init(i2c)`, `cam1_init(i2c)` |
| IMX219 (PiCam v2) | `driver/PiCamDriver.c/.h` | Register writes over I2C; `PiCam_init()` sets 2-lane, RAW10, 1920×1080, centre window |
| IMX708 (PiCam v3) | `driver/PiCamV3Driver.c/.h` | `PiCamV3_Init`, `PiCamV3_StartStreaming`, exposure/gain/focus helpers |
| HDMI bridge (T120 only) | `hdmi_driver.c/.h`, `hdmi_common.c/.h`, `hdmi_config.c/.h`, `config.h` | Configured over `I2C_CTRL_HDMI`; `hdmi_i2c_init()`, `hdmi_init()` |
| DMA glue | `dma.c` | `dma_init()` (PLIC + trap setup), `trap()`, `crash()` |
| Utilities | `common.c/.h` | `msDelay`, `UartGetChar`, `UartGetDec`, `print_hex*`, `assert`, `axi_slave_read32`, `mipi_i2c_init`, `hdmi_i2c_init`, `init/check_mem_content` |
| Software ISP | `isp.h` | `rgb2grayscale()` and software Sobel / dilation / erosion on `uint32_t` frame arrays |
| Sapphire drivers (generated) | `software/standalone/driver/*.h` | `dmasg.h`, `plic.h`, `i2c.h`, `uart.h`, `clint.h`, `spi.h`, `spiFlash.h`, `riscv.h`, `vexriscv.h` (`data_cache_invalidate_all`) |

Ti60/Ti125/Ti180 have no `hdmi_*` firmware: their display transmitter/panel is initialised by RTL from `.mem` files.

## Rules

- Reuse these helpers; search all `evsoc_*` apps and other project folders before adding a new one (root `AGENTS.md` §5).
- New register → RTL slave, then header, then `main.c`, in that order; append offsets, never renumber.
- Do not edit generated `driver/` or `bsp/` files.

---

## Dual camera (`cam_dual`)

The files are the same set as `cam_single` (see above); `DUAL_CAM` selects the dual branches.

| File | Dual-specific behaviour |
|---|---|
| `apb3_cam.h` | `#ifdef DUAL_CAM` register list (regs 0–20); `Set_RGBGain(camId, …)` writes reg 1 (cam 0) or reg 5 (cam 1); `Set_MipiRst()` writes reg 0 |
| `axi4_hw_accel.h` | `#ifdef DUAL_CAM` list: regs 0–3 write (`sobel_thresh_val`, `hw_accel_mode`, `hw_accel_mode2`, `dma_wr_init_done`), 4–10 read |
| `userDef.h` | Adds `I2C_CTRL_CAM1 = SYSTEM_I2C_2_IO_CTRL` under `DUAL_CAM` |
| `dmasg_config.h` | Same six channel macros; dual uses all of them |
| `board_config.h` | `DUAL_CAM`, `CAM1/CAM2/HW_ACCEL_START_ADDR` |
| `driver/camera.c` | `cam1_init()` probes the second camera on I2C 2 with the same auto-detect table |
| `hdmi_*.c`, `config.h` | LVDS→HDMI bridge on I2C 1 |
| `common.c` | `axi_slave_read32`, `msDelay`, UART helpers, `mipi_i2c_init`, `hdmi_i2c_init` |
| `isp.h` | Present but not called by the dual apps |

Rules: reuse before adding; append registers (RTL → header → `main.c`); never edit generated `driver/` or `bsp/`.
