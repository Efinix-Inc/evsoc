# Embedded software overview

> Covers both designs: the single-camera ISP design (`cam_single/`, all boards) first, then [Dual camera](#dual-camera-cam_dual) (`cam_dual/`, T120 only), which lists only what differs.

Bare-metal ("standalone") C firmware for the Sapphire RV32 SoC. No RTOS is used by the EVSoC apps (FreeRTOS sources only appear after BSP generation).

## Where things are

```
<project>/embedded_sw/SapphireSoc/
├── bsp/efinix/EfxSapphireSoc/   GENERATED (soc.h, bsp.h, soc.mk, linker/default.ld, openocd/*.cfg)
├── software/standalone/
│   ├── driver/                  GENERATED Sapphire drivers (dmasg.h, plic.h, i2c.h, uart.h, clint.h, riscv.h, …)
│   ├── evsoc_ispExample/        hand-written apps (only these are in git)
│   ├── evsoc_ispExample_demo/
│   ├── evsoc_ispExample_demo2/
│   ├── evsoc_ispExample_sim/
│   ├── evsoc_ispExample_timestamp/
│   ├── evsoc_selfCheck/
│   └── evsoc_writeFlash/, evsoc_readFlash/   (T120 640×480 projects only)
└── (cpu0.yaml, tool/, other example folders — generated)
```

Generated files appear only after Sapphire SoC generation (root `AGENTS.md` §3 step 1). They are not in git: never recreate them by hand, never commit them.

## Layers

| Layer | Files (per app `src/`) | Talks to |
|---|---|---|
| Application | `main.c` | everything below |
| EVSoC HAL (register maps) | `apb3_cam.h`, `axi4_hw_accel.h`, `dmasg_config.h`, `userDef.h`, `board_config.h` | custom RTL slaves, DMA |
| EVSoC drivers | `driver/camera.c`, `driver/PiCamDriver.c`, `driver/PiCamV3Driver.c`, `hdmi_*.c` (T120 only), `dma.c`, `common.c`, `isp.h` | I2C, PLIC, memory |
| Sapphire BSP + drivers | `bsp.h`, `soc.h`, `dmasg.h`, `plic.h`, `i2c.h`, `uart.h`, `clint.h`, `riscv.h`, `vexriscv.h` | SoC hardware |

Every app is a self-contained copy of these files; a fix in one app's `src/` usually has to be repeated in the others (and in other project folders).

## Hardware the firmware sees

| Base macro | Comes from | Block |
|---|---|---|
| `EXAMPLE_APB3_SLV` = `IO_APB_SLAVE_0_INPUT` | `soc.h` | Camera + display control (`common_apb3`) |
| `DMASG_BASE` = `IO_APB_SLAVE_1_INPUT` | `soc.h` | DMA controller |
| `EXAMPLE_AXI4_SLV` = `SYSTEM_AXI_A_BMB` | `soc.h` | Hardware accelerator |
| `I2C_CTRL_CAM0` = `SYSTEM_I2C_0_IO_CTRL` | `soc.h` | Camera sensor I2C |
| `I2C_CTRL_HDMI` = `SYSTEM_I2C_1_IO_CTRL` | `soc.h` (T120 only) | LVDS→HDMI bridge |
| `CAM_START_ADDR`, `GRAYSCALE_START_ADDR`, `SOBEL_START_ADDR` | `board_config.h` | Frame buffers in external memory |

## Build / run in one line each

- Build: `riscv-none-elf-gcc` via the BSP makefiles (`efinity-build` or `sapphire-firmware-build` skill). `.bin` for flash, `.elf` for JTAG.
- Run: flash combined image (SPI Active) or JTAG-load `.bit` + `.elf` (`efinity-flash`).
- Check: UART 115200 prints `Hello Efinix Edge Vision SoC!!`; the display shows a colour bar for 5 s, then live video.

## Related docs

`firmware-architecture.md` · `hal-and-drivers.md` · `camera-configuration.md` · `dma-configuration.md` · `application-flow.md` · `sapphire-soc-bsp.md` · `hw-sw-integration.md`

---

## Dual camera (`cam_dual`)

Bare-metal C on a single-core Sapphire RV32 SoC, same structure as `cam_single` (see above).

```
<project>/embedded_sw/SapphireSoc/
├── bsp/…                       GENERATED (soc.h, bsp.h, default.ld, openocd cfg) — not in git
├── software/standalone/driver/ GENERATED Sapphire drivers (dmasg.h, plic.h, i2c.h, …)
└── software/standalone/
    ├── evsoc_dualCam/          fixed-mode reference app (edit main.c toggles)
    ├── evsoc_dualCam_demo/     UART-selectable demo modes a–e
    └── evsoc_selfCheck/        regression suite (selfCheck/*.c)
```

### Dual-specific hardware view

| Macro | Value / source | Use |
|---|---|---|
| `DUAL_CAM` | `board_config.h` | Switches `apb3_cam.h`, `axi4_hw_accel.h`, `userDef.h` to the dual layouts |
| `I2C_CTRL_CAM0` / `I2C_CTRL_CAM1` | `SYSTEM_I2C_0_IO_CTRL` / `SYSTEM_I2C_2_IO_CTRL` | Camera 1 / camera 2 |
| `I2C_CTRL_HDMI` | `SYSTEM_I2C_1_IO_CTRL` | LVDS→HDMI bridge |
| `EXAMPLE_APB3_SLV`, `DMASG_BASE`, `EXAMPLE_AXI4_SLV` | APB slave 0, APB slave 1, AXI slave A | as single-cam |
| `CAM1_START_ADDR`, `CAM2_START_ADDR`, `HW_ACCEL_START_ADDR` | `0x01000000`, `0x02000000`, `0x03000000` | Frame buffers |

`board_config.h` also sets `BOARD_T120F324` or `BOARD_T120F576`, `HAS_HDMI`, `HAS_MIPI_RST`, `FRAME_WIDTH/HEIGHT` 1280×720.

### Evidence on the board

UART 115200: `Hello Efinix Edge Vision SoC (Dual-Camera)!!`, then `Camera0 detected: …` and `Camera1 detected: …`. Display (unverified by an agent): colour bar, then the merged view.

Related: `firmware-architecture.md` · `hal-and-drivers.md` · `camera-configuration.md` · `dma-configuration.md` · `application-flow.md` · `sapphire-soc-bsp.md` · `hw-sw-integration.md`
