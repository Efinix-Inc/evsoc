# Sapphire SoC configuration and the generated BSP (`soc.h`)

> Covers both designs: the single-camera ISP design (`cam_single/`, all boards) first, then [Dual camera](#dual-camera-cam_dual) (`cam_dual/`, T120 only), which lists only what differs.

## Source of truth

`ip/SapphireSoc/settings.json` is the only Sapphire file in git. Generating the IP (IP Manager Python API, `generate_ip()`; `efinity-build` skill) produces:

- `ip/SapphireSoc/SapphireSoc.v` (+ RAM init `.bin`, templates, testbench) — RTL
- `embedded_sw/SapphireSoc/bsp/efinix/EfxSapphireSoc/include/soc.h`, `bsp.h`, `soc.mk`, `soc.dts`
- `embedded_sw/SapphireSoc/bsp/efinix/EfxSapphireSoc/linker/default.ld`, `openocd/*.cfg`
- `embedded_sw/SapphireSoc/software/standalone/driver/*.h` (incl. `dmasg.h`)

`soc.h` is a pure function of `settings.json`: to change a macro in `soc.h`, change the setting and regenerate. Never edit `soc.h`, and never commit generated output.

## Key settings per project (`settings.json` → `conf`)

| Setting | T120 (all 4) | Ti60F225_dsi | Ti125F225_hdmi | Ti180J484_hdmi |
|---|---|---|---|---|
| `CpuCount` (cores) | 1 | 1 | 1 | 1 |
| `Frequency` (SoC MHz) | 100 | 300 | 200 | 300 |
| `PeriFrequencyEnable` / `PeriFrequency` | off / – | on / 100 | on / 200 | on / 100 |
| `ICacheSize` / `DCacheSize` | 4096 / 4096 | same | same | same |
| `ATMEXT` (A) / `CMREXT` (C) / `FPU` (F/D) | 0 / 0 / 0 | 0 / 0 / 0 | 0 / 0 / 0 | 0 / 0 / 0 |
| `CustomInstruction` | 0 | 0 | 0 | 0 |
| `DDR_AXI4` / `DDRWidth` | 0 / 128 | 0 / 128 | 1 / 128 | 1 / 512 |
| `AXIMaster` (SoC AXI master) | 0 | 0 | 1 (128-bit) | 0 |
| `AXISlave` / `AXISlaveSize` | 1 / 16 MiB | same | same | same |
| `APBSlave0`, `APBSlave1` | 1, 1 | 1, 1 | 1, 1 | 1, 1 |
| `SPI0`, `SPI1` | 1, 0 | 1, 0 | 1, 0 | 1, 1 |
| `I2C0`, `I2C1`, `I2C2` | 1, 1, 1 | 1, 0, 0 | 1, 0, 0 | 1, 0, 0 |
| `SOFT_TAP` | 0 | 0 | 0 | 0 |
| `LDSize` / `LDStackSize` | 124 / 4 | 124 / 4 | 4092 / 1024 | 124 / 4 |

`FPEXT` is 1 on T120, Ti60 and Ti180 and 0 on Ti125; with `FPU` = 0 no F/D extension is generated (Ti60 `soc.h`: `SYSTEM_RISCV_ISA_EXT_F 0`). Check the Sapphire RV32 UG before relying on `FPEXT`.

### Resulting ISA (from the generated Ti60 `soc.h`)

`RV32I` + `M` + `Zicsr` + `Zifencei`; `A`, `C`, `F`, `D` = 0. `soc.mk` sets `RV_M=yes` only, so the firmware is built for `rv32im`. One core: only `SYSTEM_PLIC_SYSTEM_CORES_0_EXTERNAL_INTERRUPT` exists, `BSP_PLIC_CPU_0` is the only target, no SMP.

## Interrupt IDs (PLIC)

From `settings.json` (`*_INT_ID`, enabled peripherals only) and, where generated, `soc.h`:

| Source | `soc.h` macro | T120 | Ti60 | Ti125 | Ti180 |
|---|---|---|---|---|---|
| UART 0 | `SYSTEM_PLIC_SYSTEM_UART_0_IO_INTERRUPT` | 1 | 1 | 1 | 1 |
| SPI 0 | `SYSTEM_PLIC_SYSTEM_SPI_0_IO_INTERRUPT` | 2 | 2 | 4 | 4 |
| SPI 1 | `SYSTEM_PLIC_SYSTEM_SPI_1_IO_INTERRUPT` | – | – | – | 5 |
| I2C 0 (camera) | `SYSTEM_PLIC_SYSTEM_I2C_0_IO_INTERRUPT` | 3 | 3 | 8 | 8 |
| I2C 1 (HDMI) | `SYSTEM_PLIC_SYSTEM_I2C_1_IO_INTERRUPT` | 4 | – | – | – |
| I2C 2 (camera 2) | `SYSTEM_PLIC_SYSTEM_I2C_2_IO_INTERRUPT` | 5 | – | – | – |
| User interrupt A (DMA) | `SYSTEM_PLIC_USER_INTERRUPT_A_INTERRUPT` | 6 | 6 | 16 | 16 |
| AXI slave A (accel) | `SYSTEM_PLIC_SYSTEM_AXI_A_INTERRUPT` | see generated `soc.h` | 30 | see generated `soc.h` | see generated `soc.h` |

Firmware uses the macros, never the numbers (`userDef.h`: `PLIC_DMASG_CHANNEL = SYSTEM_PLIC_USER_INTERRUPT_A_INTERRUPT`), so ID changes only need regeneration — as long as every app's code uses the macro.

## Address map (generated Ti60 `soc.h`; confirm per project after generation)

| Macro | Address | Size | Use |
|---|---|---|---|
| `SYSTEM_DDR_BMB` | `0x00001000` | `0xE0000000` | External memory (program + frame buffers); JTAG entry `0x1000` |
| `SYSTEM_AXI_A_BMB` | `0xE1000000` | 16 MiB | Accelerator AXI slave (`EXAMPLE_AXI4_SLV`) |
| `SYSTEM_BMB_PERIPHERAL_BMB` | `0xF8000000` | 16 MiB | Peripheral window |
| `SYSTEM_UART_0_IO_CTRL` | `0xF8010000` | | UART |
| `SYSTEM_SPI_0_IO_CTRL` | `0xF8014000` | | SPI flash |
| `SYSTEM_I2C_0_IO_CTRL` | `0xF8015000` | | Camera I2C |
| `IO_APB_SLAVE_0_INPUT` | `0xF8100000` | 64 KiB | Camera/display regs (`EXAMPLE_APB3_SLV`) |
| `IO_APB_SLAVE_1_INPUT` | `0xF8110000` | 64 KiB | DMA (`DMASG_BASE`) |
| `SYSTEM_CLINT_CTRL` | `0xF8B00000` | | Timer (`SYSTEM_CLINT_HZ` = 100 MHz on Ti60) |
| `SYSTEM_PLIC_CTRL` | `0xF8C00000` | | Interrupt controller (`BSP_PLIC`) |
| `SYSTEM_RAM_A_CTRL` | `0xF9000000` | 4 KiB | On-chip RAM (bootloader) |

`Base_M_AXIS` = `0xE1000000` and `Base_M_IO` = `0xF8000000` in `settings.json` set the AXI-slave and peripheral bases for all projects; other addresses (I2C 1/2, SPI 1) appear only in that project's generated `soc.h`. Use the `sapphire-memory-map` skill to extract and cross-check.

## `bsp.h` essentials

`BSP_PLIC`, `BSP_PLIC_CPU_0`, `BSP_UART_TERMINAL` (UART 0, 115200, 8 data bits), `BSP_CLINT`, `BSP_CLINT_HZ`, `bsp_uDelay()`, `bsp_printf()`.

## Changing the SoC

1. Edit `ip/SapphireSoc/settings.json` only through the IP Manager (or its Python API) and regenerate.
2. If you add a peripheral/interrupt: wire the new SoC ports in `edge_vision_soc.v`, add pins in `peri.xml`, use the new `soc.h` macro in firmware.
3. Rebuild bitstream **and** firmware (the BSP changed).
4. After the task, `git checkout` `settings.json` unless the change is the deliverable.

---

## Dual camera (`cam_dual`)

How generation works, what `soc.h` / `bsp.h` contain and the regeneration rules are in the single-camera sections above. Generated files are not in git; never edit `soc.h`.

### `ip/SapphireSoc/settings.json` (both dual projects)

| Setting | Value | Meaning |
|---|---|---|
| `CpuCount` | 1 | one RV32 core (`BSP_PLIC_CPU_0` only) |
| `Frequency` | 100 | SoC clock MHz (`soc_clk`, SDC 10 ns) |
| `PeriFrequencyEnable` | 0 | peripherals on the SoC clock |
| `ICacheSize` / `DCacheSize` | 4096 / 4096 | 1-way each |
| `ATMEXT` / `CMREXT` / `FPU` / `CustomInstruction` | 0 / 0 / 0 / 0 | no A, C, F/D, no custom instructions → `rv32im` (+ Zicsr, Zifencei) |
| `DDR` / `DDR_AXI4` / `DDRWidth` | 1 / 0 / 128 | CPU on DDR port A, 128-bit |
| `AXISlave` / `AXISlaveSize` | 1 / 16 MiB | accelerator window at `Base_M_AXIS` = `0xE1000000` |
| `APBSlave0` / `APBSlave1` (`APBSlave0_Size` 64 KiB) | 1 / 1 | camera-display regs / DMA |
| `Base_M_IO` | `0xF8000000` | peripheral window |
| `UART0` | on | console 115200 |
| `SPI0` / `SPI1` | 1 / 0 | SPI flash |
| `I2C0` / `I2C1` / `I2C2` | 1 / 1 / 1 | camera 1 / HDMI bridge / camera 2 |
| `USER_0_INTR` | 1 | `userInterruptA` ← DMA |
| `SOFT_TAP` | 0 | hard JTAG user TAP |
| `DEVKIT` | 2 (F324) / 3 (F576) | board preset |

### PLIC interrupt IDs (from `*_INT_ID`)

| Source | `soc.h` macro | ID |
|---|---|---|
| UART 0 | `SYSTEM_PLIC_SYSTEM_UART_0_IO_INTERRUPT` | 1 |
| SPI 0 | `SYSTEM_PLIC_SYSTEM_SPI_0_IO_INTERRUPT` | 2 |
| I2C 0 (cam 1) | `SYSTEM_PLIC_SYSTEM_I2C_0_IO_INTERRUPT` | 3 |
| I2C 1 (HDMI) | `SYSTEM_PLIC_SYSTEM_I2C_1_IO_INTERRUPT` | 4 |
| I2C 2 (cam 2) | `SYSTEM_PLIC_SYSTEM_I2C_2_IO_INTERRUPT` | 5 |
| User interrupt A (all 6 DMA channels) | `SYSTEM_PLIC_USER_INTERRUPT_A_INTERRUPT` | 6 |
| AXI slave A | `SYSTEM_PLIC_SYSTEM_AXI_A_INTERRUPT` | read the generated `soc.h` (source tied to 0 in RTL) |

Firmware uses only the macros. Confirm all IDs and addresses in the generated `soc.h` (`sapphire-memory-map` skill) after generation.
