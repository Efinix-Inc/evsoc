# Project configuration — `edge_vision_soc.xml`, `edge_vision_soc.peri.xml`, `.sdc`

> Covers both designs: the single-camera ISP design (`cam_single/`, all boards) first, then [Dual camera](#dual-camera-cam_dual) (`cam_dual/`, T120 only), which lists only what differs.

Three files define how each project folder is built. All are XML/text and may be hand-edited; when you do, report each change as `setting: old → new (hand-edited, not via Efinity GUI/Interface Designer)`. Do not commit `.xml` changes that come only from opening the project in a newer Efinity.

## 1. Project file `edge_vision_soc.xml`

| Section | Contents | Edit when |
|---|---|---|
| `<efx:device_info>` | family, device, timing model (all `C4`) | Porting to another device (`efinity-interface` / `migrate-board`) |
| `<efx:design_info>` | top module `edge_vision_soc`; design files: `edge_vision_soc.v`, `source/source.f`, `evsoc_defines.v`, each static IP's `.v/.sv` | Adding/removing RTL files (prefer `source/source.f`) |
| `<efx:interface_info>` | `edge_vision_soc.peri.xml` | — |
| `<efx:constraint_info>` | `edge_vision_soc.sdc` | Adding an extra SDC |
| `<efx:ip_info>` | `SapphireSoc` → `ip/SapphireSoc/settings.json` (the only dynamic IP) | — |
| `<efx:synthesis tool_name="efx_map">` | `mode`, `retiming`, `fanout-limit`, `include` dirs, … | Synthesis tuning (`efinity-project-settings`) |
| `<efx:place_and_route tool_name="efx_pnr">` | `optimization_level`, `seed`, `placer_effort_level`, `max_threads` | Timing closure |
| `<efx:bitstream_generation tool_name="efx_pgm">` | `mode` (`active`), `width`, `bitstream_compression`, `generate_hex/bit` | Programming changes |

### Place-and-route settings per project (current values)

| Project | Device | `seed` | `placer_effort_level` | `optimization_level` | synth `mode` | `bitstream_compression` |
|---|---|---|---|---|---|---|
| T120F324_1280_720 | T120F324 | 4 | 4 | TIMING_3 | speed | off |
| T120F324_640_480 | T120F324 | 4 | 4 | TIMING_3 | speed | off |
| T120F576_1280_720 | T120F576 | 1 | 2 | TIMING_3 | speed | on |
| T120F576_640_480 | T120F576 | 1 | 2 | TIMING_3 | speed | on |
| Ti60F225_dsi | Ti60F225 | 0 | 2 | (not set) | speed | on |
| Ti125F225_hdmi | Ti125F225 | 3 | 2 | TIMING_3 | speed | on |
| Ti180J484_hdmi | Ti180J484 | 0 | 2 | (not set) | speed | on |

Example (T120F324):

```xml
<efx:place_and_route tool_name="efx_pnr">
    <efx:param name="work_dir" value="work_pnr" value_type="e_string"/>
    <efx:param name="optimization_level" value="TIMING_3" value_type="e_option"/>
    <efx:param name="seed" value="4" value_type="e_integer"/>
    <efx:param name="placer_effort_level" value="4" value_type="e_option"/>
    <efx:param name="max_threads" value="-1" value_type="e_integer"/>
```

- **`seed`** — placer random seed. Changing it moves placement; slack changes are often noise. Pick a seed by sweeping several (`efinity-seed-sweep`), then commit only the winning value.
- **`placer_effort_level`** — higher spends more run time on placement quality (`efinity-closure-options`).
- **`optimization_level`** — P&R goal (`TIMING_*`, etc.; `efinity-opt-sweep`).
- Check timing after every change: `outflow/edge_vision_soc.timing.rpt` must have no negative slack (`efinity-timing`).
- Command-line overrides exist in `efx_run`; prefer them for sweeps so the `.xml` stays clean until a winner is chosen.

## 2. Interface file `edge_vision_soc.peri.xml` (Interface Designer)

Defines every FPGA periphery block: GPIO pins, PLLs and their output clocks, MIPI RX/TX or D-PHY, LVDS TX, DDR, JTAG user TAP, clock muxes. Instance and pin names must equal the top-level port names in `edge_vision_soc.v`.

| Board | PLL instances (by lock-signal name) | Other key blocks |
|---|---|---|
| T120 | `mipi_pll_locked` (→ `mipi_pclk`, `mipi_cal_clk`), `lvds_pll_locked` (→ `tx_slowclk`, `tx_fastclk`), `axi_clk_locked` (→ `axi_clk`, `soc_clk`, `dma_clk`), `ddr_clk_locked` (→ `ddr_clk`) | `mipi` RX ×1, `lvds` ×9, `ddr`, `jtag` |
| Ti60 | `i_pll_locked`, `i_mipi_tx_pll_locked`, `i_hbramClk_pll_locked` | `mipi_dphy` (RX + DSI TX), HyperRAM GPIO, `jtag` |
| Ti125 | `pll_ddr_LOCKED`, `pll_sys`, `pll_osc2_LOCKED`, `pll_osc3_LOCKED` | `mipi_dphy`, DDR3L GPIO, HDMI YUV GPIO |
| Ti180 | `pll_osc2_LOCKED`, `pll_osc3_LOCKED`, `pll_sys_LOCKED`, `pll_ddr_LOCKED` | `mipi` (D-PHY RX), hard DDR, HDMI YUV GPIO |

Frequencies: take them from the PLL settings in the file or from `create_clock` in the SDC; never invent them. Differences between sibling projects (e.g. 640×480 vs 1280×720 LVDS PLL, T120F576 dual-cam `axi_clk_locked` PLL) are intentional.

Rules:

- Prefer the Interface Designer Python API (`efinity-interface` skill) over raw XML edits; if you hand-edit, keep the file well-formed and regenerate the SDC/constraint outputs with the tool afterwards.
- Changing a PLL output means re-checking every consumer clock domain and `MIPI_PCLK_CLK_RATE`.
- Ti125/Ti180 HDMI resolution: change `hdmi_yuv_clk` output clock to the PLL output named in `evsoc_defines.v`.

## 3. Timing constraints `edge_vision_soc.sdc`

Generated by Interface Designer (header: "WARNING: Any manual changes made to this file will be lost"). It holds `create_clock` for every PLL output, `set_clock_groups -exclusive` (all clock domains treated as unrelated) and I/O delays. Put hand-written constraints in a separate SDC added to `<efx:constraint_info>`, and lint with `efinity-sdc-lint`.

## Related

- Sapphire SoC `settings.json`: `sapphire-soc-bsp.md`.
- Build/flash commands: root `AGENTS.md` §3, `efinity-build`, `efinity-flash`.
- Clean-up after a build: `git checkout` `settings.json` and the project `.xml`.

---

## Dual camera (`cam_dual`)

Structure and editing rules are the same as single-camera; read the single-camera sections above for what each XML section and setting means. Report every hand edit as `setting: old → new (hand-edited)`; don't commit `.xml` changes caused only by opening in a newer Efinity.

### Current place-and-route / bitstream settings

| Project | Device | `seed` | `placer_effort_level` | `optimization_level` | synth `mode` | `bitstream_compression` |
|---|---|---|---|---|---|---|
| `T120F324_1280_720_dualCam` | T120F324 (C4) | 4 | 4 | TIMING_3 | speed | off |
| `T120F576_1280_720_dualCam` | T120F576 (C4) | 3 | 4 | TIMING_3 | speed | off |

```xml
<efx:place_and_route tool_name="efx_pnr">
    <efx:param name="optimization_level" value="TIMING_3" value_type="e_option"/>
    <efx:param name="seed" value="4" value_type="e_integer"/>          <!-- F576: 3 -->
    <efx:param name="placer_effort_level" value="4" value_type="e_option"/>
```

The dual design is larger than single-camera (two camera paths, 6 DMA channels, merger), so timing margins are tighter. To close timing: `efinity-opt-sweep` → `efinity-seed-sweep` → `efinity-closure-options`; check `outflow/edge_vision_soc.timing.rpt` for negative slack after each run; commit only the chosen seed.

### Design files in the `.xml`

Same as T120 single-camera plus `ip/hw_accel_dual_cam_fifo/hw_accel_dual_cam_fifo.sv` (and its include dir). `source/source.f` lists all RTL, including the unused single-camera modules.

### `edge_vision_soc.peri.xml`

| PLL (lock net) | Outputs |
|---|---|
| `mipi_pll_locked` | `mipi_pclk`, `mipi_cal_clk` |
| `lvds_pll_locked` | `tx_slowclk`, `tx_fastclk` |
| `axi_clk_locked` | `axi_clk`, `soc_clk`, `dma_clk` (F324 and F576 use different multiplier/divider settings) |
| `ddr_clk_locked` | `ddr_clk` |

Other blocks: **two** `mipi` RX blocks (`mipi_rx_inst1`, `mipi_rx_inst2`), 9 `lvds` TX, `ddr`, `jtag`, GPIO for 3 I2C buses, UART, SPI, `cam1_rstn`, `cam2_rstn`, `hdmi_rstn`, LEDs, DIPs.

### `edge_vision_soc.sdc`

Generated by Interface Designer. Clocks (period ns): `mipi_pclk` 10.000, `axi_clk` 10.000, `soc_clk` 10.000, `dma_clk` 15.714 (F324) / 15.000 (F576), `tx_slowclk` 26.936, `tx_fastclk` 7.696, `ddr_clk` 2.500; all groups exclusive. Put manual constraints in a separate SDC.
