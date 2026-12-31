# AGENTS.md — Edge Vision SoC (EVSoC)

Efinix FPGA + Sapphire RV32 RISC-V edge-vision SoC framework. **Precedence:** user instructions → this file → `README.md` and Efinix documentation (§6) → general coding conventions.

## 1. Overview

- **Branches:** `main` = Sapphire RV32 SoC (work here). `evsoc_ruby` = legacy Ruby SoC; never mix code between them. `ti125f225-evsoc` was the Ti125F225 board-support branch; it is merged into `main` (PR #3), so ignore it.
- **Designs:** ISP (`cam_single`) and dual camera (`cam_dual`, Trion T120 only).
- **Boards:** T120 BGA324/BGA576, Ti60 F225, Ti125 F225 (`cam_single/Ti125F225_hdmi`), Ti180 J484.
- **Ti125:** set up with `docs/Ti125F225_hardware_setup.md`, not the README quick start. It needs Efinity 2026.2+ (2026.1 needs the guide's OpenOCD edit) and loads the `.bit` over JTAG, which is lost on reset. For a persistent image, `flash.cmd` (§3) writes the flash through JTAG Bridge over USB1 (loader `u006E0A79.bit`, erase-and-write, so no erase size is needed). README erase sizes and programming modes do not cover Ti125: never use another board's erase size or `--mode active` on it. The toolkit has not yet been run on a Ti125 board: report the flash and boot result to the user.
- **Cameras:** Raspberry Pi Camera v2 (IMX219) and v3 (IMX708); `driver/camera.c` detects which is connected and calls `PiCamDriver.c` or `PiCamV3Driver.c`.

```
Camera ─MIPI CSI-2─▶ CSI-2 RX ─▶ Pre-processor (gain, RAW→RGB, crop/scale, optional grayscale)
   ─S2MM DMA─▶ Memory (DDR; HyperRAM on Ti60) ─MM2S DMA─▶ Accelerator (Sobel/dilation/erosion)
   ─S2MM DMA─▶ Memory ─MM2S DMA─▶ Post-processor (display module) ─▶ Display (HDMI via LVDS on T120, MIPI DSI on Ti60, HDMI on Ti125/Ti180)

Firmware reaches DMA via APB3, camera/display via a shared APB3 slave, accelerator via an AXI4 slave.
Dual camera adds a second camera path, an image merger, and the CAM2 S2MM and second accelerator MM2S channels of the 6-channel DMA (0–5).
```

## 2. Layout

Each project folder is a self-contained copy: do not consolidate folders or share code unless asked. Verify paths against the real tree (older releases used a flat layout and Coral-camera variants).

- **RTL:** `edge_vision_soc.v` (top), `evsoc_defines.v` (resolution/mode macros), `source/`, `ip/`. Pin and clock settings are in `edge_vision_soc.peri.xml` (Interface Designer).
- **Firmware:** `embedded_sw/SapphireSoc/software/standalone/evsoc_*/src/`. `board_config.h` holds board settings; `userDef.h` holds peripheral base addresses; register offsets are in `axi4_hw_accel.h` (accelerator) and `apb3_cam.h` (camera/display).

**Apps:** `evsoc_selfCheck` (hardware test) everywhere; `evsoc_ispExample` and its variants (`_demo` UART, `_demo2` switches, `_sim`, `_timestamp`) in `cam_single`; `evsoc_dualCam` (+`_demo`) in `cam_dual`; `evsoc_writeFlash`/`evsoc_readFlash` only in the T120 640×480 projects.

**Design-level agents and docs:** [`cam_single/AGENTS.md`](cam_single/AGENTS.md) and [`cam_dual/AGENTS.md`](cam_dual/AGENTS.md) add design-specific rules and index the shared design docs in `docs/` (each covers single camera, then a "Dual camera" section; RTL architecture, top level, camera, DMA, display, image processing; firmware overview, architecture, HAL/drivers, camera and DMA configuration, application flow; project XML/peri.xml settings incl. seed and placer effort; Sapphire `settings.json` → `soc.h` cores, extensions and interrupt IDs; HW/SW integration). Read the folder's `AGENTS.md` before working inside it.

**Common tasks: where to start.** Doc names are in `docs/`; `evsoc-*` skills are EVSoC's own, the others come from the toolkit (§7).

| Task | Start with |
|---|---|
| Replace Sobel/dilation/erosion with your own accelerator | Skill evsoc-accelerator; `image-processing.md`, change checklist in `hw-sw-integration.md` |
| Change the output resolution | Skill evsoc-resolution; `display-subsystem.md`. Ti60 is fixed at 540×540 |
| Use another camera or sensor | Skill evsoc-camera; `camera-configuration.md`, `camera-subsystem.md` for RTL changes |
| Move buffers or change DMA transfers | Skill evsoc-dma; `dma-configuration.md` |
| Run the design on your own board | Skill evsoc-port-board; `project-configuration.md` |
| Build fails or timing is not met | Skills efinity-build, efinity-timing, efinity-seed-sweep; seeds per project in `project-configuration.md` |
| No boot message, no camera or no display | Skill evsoc-bringup (then efinix-boot-debug, efinix-uart); `application-flow.md` |
| Firmware hangs or crashes | Skill sapphire-riscv-debug |
| Change, add or upgrade an IP core, or change the external memory | Skills efinity-ip, efinity-external-memory (only when the user asks, §4) |
| Find what a pin connects to on a development kit | Skill efinix-board-pins (pin maps for the T120, Ti125F225 and Ti180J484 kits); Ti60F225 has no pin map, so use its schematic (skill evsoc-port-board) |
| See signals inside the FPGA | Skill efinix-debug-core to add the Logic Analyzer, then efinix-debug-capture |
| An Efinix tool prints an error | Skill efinix-knowledge-base first, then efinity-messages |
| Look up a spec, pinout, register or IP setting in the Efinix documents | Skill efinix-docs (offline search of the Efinix documents and answered forum threads); without it, the guides in §6 |

## 3. Build and validation

Never claim synthesis, compilation, timing closure, simulation or board tests succeeded unless you ran them, or report unmeasured performance figures. You cannot see the display: report it as unverified, and use the board UART (115200 baud) as evidence, identified by its boot message `Hello Efinix Edge Vision SoC`, not by port number. Tool versions are in `README.md`.

**Build and program with the toolkit** (§7). Windows uses the `.cmd` wrappers, Linux the `.sh` twins with the same arguments (`agent-toolkit/tools/build.sh ...`). They find Efinity and the RISC-V IDE in their standard install folders and set up the environment themselves, so do not run `setup.bat` by hand or search the drive. `<project>` is a project folder such as `cam_single/Ti60F225_dsi`; `<app>` is an `evsoc_*` app.
1. **Build:** `agent-toolkit\tools\build.cmd <project> <app>` generates the Sapphire SoC and BSP, runs `efx_run`, checks timing and compiles the app (skill efinity-build). To generate the SoC only: `agent-toolkit\tools\gen_soc.cmd <project>`.
2. **Program (default, no need to ask):** `agent-toolkit\tools\flash.cmd <project> <app> --expect "Hello Efinix Edge Vision SoC"` builds the combined image from the app's `.bin`, writes it to flash (SPI Active, or JTAG Bridge where the board needs it, e.g. Ti180) and checks the boot message on the UART (skill efinity-flash). `--reboot` restarts from flash without writing.
3. **Clean up:** `git checkout` `settings.json` and the project `.xml`.

Background, for when a tool fails or the user builds by hand:
- Every project's `ip/SapphireSoc/` holds only `settings.json`. Generation also produces the BSP (`bsp.h`, `soc.h`, `default.ld`) and DMA driver (`dmasg.h`), which are not in the repo, so do not search for or recreate them.
- Timing is met if `outflow/edge_vision_soc.timing.rpt` has no negative slack. Firmware uses the IDE's `riscv-none-elf-gcc` with the generated BSP (`.bin` for flash, `.elf` for JTAG).
- Flash erase sizes and the image layout are in `README.md` (Ti60 `0x800000`). Never run Efinity's `python311\bin\python.exe` directly: without `setup.bat` it fails with `No module named 'encodings'`. Run toolkit tools with `agent-toolkit\tools\efx.cmd <tool>.py` (Linux `efx.sh`).

- **Simulation:** `cd <project>/sim && source <efinity>/bin/setup.sh && python3 run.py [-b app.bin]` (SoC only, no MIPI/LVDS/DSI/HDMI I/O).
- **Quick JTAG load** (only if asked; lost on reset): close IDE debug sessions, load the `.bit`, then the `.elf` via `<riscv-ide>/openocd/bin/openocd` with the BSP's `ftdi_ti.cfg` + `debug_ti.cfg`; entry `0x1000`.

## 4. Rules

**HW/SW consistency** (RTL and firmware build separately; nothing warns when they drift)
- **Resolution:** `MIPI_FRAME_WIDTH/HEIGHT` (camera input, in `evsoc_defines.v`) must match the camera driver. Keep it 1920×1080: either camera may be connected, and PiCam v3 supports no other size. Change output resolution in three places only: the macro in `evsoc_defines.v`; on Ti125/Ti180, `hdmi_yuv_clk` in `edge_vision_soc.peri.xml`; and `FRAME_WIDTH/HEIGHT` in every app's `embedded_sw/SapphireSoc/software/standalone/*/src/board_config.h` (including `_sim`, `evsoc_selfCheck`). DMA lengths follow `FRAME_*`. A smaller output is cropped top-left (`CROP_SCALE=0`), not scaled. `sim/` ignores `evsoc_defines.v`; report, don't fix, its oversized 720p `VIDEO_HSP/VSP` (684/365 vs 40/5). Ignore the stale `main.cc` comment.
- **DMA lengths:** when changing the frame size or accelerator mode, update the DMA transfer lengths consistently. Copy the existing DMA formulas from `_demo`/`_demo2`; do not derive new ones manually.
- **Registers:** never renumber offsets; append. A new register updates the RTL slave, its header (`axi4_hw_accel.h` or `apb3_cam.h`) and `main.c` together.
- **Dual camera:** define `DUAL_CAM` in both `evsoc_defines.v` and `board_config.h`, or neither; edit only the modules the design instantiates.

**Generated and tool-managed files**
- Do not edit generated IP or BSP output (UG-EVSOC documents the one `default.ld` exception for `evsoc_writeFlash`), and do not reconfigure IPs other than Sapphire unless asked.
- Pins and clocks (`edge_vision_soc.peri.xml`) may be hand-edited; don't search for or launch Efinity. Report each change (setting, old → new) and that it was hand-edited, not made in Interface Designer.
- `board_config.h` is maintained by hand despite its header comment; buffer addresses differ per app.

**Style**
- Keep RTL interfaces and signal/instance names (Interface Designer depends on them), and keep firmware names, the `main.c` section layout and commented-out toggles.

**Never**
- Invent register addresses or offsets, clock frequencies, timing values or pin assignments; take them from the repository or the guides in §6.
- Commit bitstreams, `.hex/.bin/.elf` (except `sim/` memory images), `build/`, Efinity `outflow`, or IDE files (`.metadata`, `ideconfig.properties`). `.gitignore` covers the build output of every project folder and `.agent-cache/`; still check `git status` before committing.
- Commit project `.xml` changes caused only by opening in a newer Efinity (not backwards compatible).
- Edit resource-utilisation tables without running the build, or reformat unrelated code.

## 5. Workflow

1. **Reuse first.** Before adding RTL, firmware, drivers, helpers or registers, search every `evsoc_*` app, `driver/`, the register headers and the same file in other project folders, and extend what exists.
2. **Scope.** List every affected file and folder (RTL, headers, firmware, sim). Apply a fix to every folder it affects; leave other boards unchanged unless asked.
3. **Order.** RTL → headers → firmware. Any RTL change means checking firmware.
4. **Verify and report:** build or simulate (§3) only if the toolkit finds Efinity (`agent-toolkit\tools\env.cmd` reports it) or the user gave its path; don't search for installs, and keep scratch files in `.agent-cache\`. State what changed, what was verified and what was not, and how to check it on the board (UART message, expected display).
5. **Answer briefly:** point to the guide or section and list only the steps, traps and gaps it leaves out; do not restate its tables or prose, and do not cite this file as a source.

## 6. References and escalation

When unsure, read in this order: `README.md`, UG-EVSOC, the relevant guide below (through the efinix-docs search when it is installed), then the repository; then ask the user. If sources disagree (code vs README vs guide, or a stale comment), report the discrepancy and cite each source instead of picking one silently.

**Documentation search first, PDF second.** For every Efinix guide link in this repository (below, in `docs/`, in the READMEs and in the skills): if the efinix-docs documentation search is installed, search it first and open the PDF only when the search doesn't answer. If it isn't installed, open the PDF; skill efinix-docs can install the search with the user's agreement. Board schematics are not in the search: use the pin maps (skill efinix-board-pins) or the schematic PDF. The links always open the latest version of each guide. Open only the guide the task needs, and say which version you used. Board setup guides are in `docs/` (currently Ti125F225 only; other boards use UG-EVSOC), so read them directly rather than listing or searching the repo.

- [Edge Vision SoC User Guide (UG-EVSOC)](https://www.efinixinc.com/support/docsdl.php?s=ef&pn=UG-EVSOC)
- [DMA Controller Core User Guide](https://www.efinixinc.com/support/docsdl.php?s=ef&pn=DMA-CORE)
- [Efinity Software User Guide](https://www.efinixinc.com/support/docsdl.php?s=ef&pn=UG-EFN-SOFTWARE)
- [Sapphire RV32 SoC User Guide](https://www.efinixinc.com/support/docsdl.php?s=ef&pn=SAPPHIREUG) (RV32 only; the RV64 and High-Performance RV32 guides do not apply)
- [Efinity RISC-V Embedded Software IDE User Guide](https://www.efinixinc.com/support/docsdl.php?s=ef&pn=UG-EFN-EMBEDDED-IDE)

**When the repository, the guides and the toolkit don't answer it**, tell the user where to go rather than guessing:
- EVSoC design problems and a wrong `evsoc-*` skill: [EVSoC GitHub issues](https://github.com/Efinix-Inc/evsoc/issues).
- A wrong shared skill or toolkit tool (anything under `agent-toolkit/`): [agent-toolkit GitHub issues](https://github.com/Efinix-Inc/agent-toolkit/issues).
- Efinity, IP, device or board questions: search efinix-docs first when it is installed (it holds the forum threads Efinix staff have answered), then [Efinix support](https://www.efinixinc.com/support/) and the [Efinix forum](https://forum.efinix.net/) (needs an Efinix account).
- For a support request, offer to collect the logs and changed files: `agent-toolkit\tools\efx.cmd run_log.py bundle --out .agent-cache/repro.zip --files <files>` (Linux `efx.sh`). Never include anything the user hasn't agreed to share.

## 7. Agent toolkit and EVSoC skills

- **Two sets of skills.** `agent-toolkit/` is the shared Efinix toolkit (skills and tools), a Git submodule of [agent-toolkit](https://github.com/Efinix-Inc/agent-toolkit) whose commit is recorded in this repository. If `agent-toolkit/` is empty, the clone was made without submodules: run `git submodule update --init`. `skills/` holds EVSoC's own `evsoc-*` skills. `.claude/skills/` and `.agents/skills/` hold pointers to both.
- **Session start, every session:** Claude Code runs the sync itself through the `SessionStart` hook (`.claude/settings.json` runs `.claude/hooks/sync_skills.sh`, which uses the first working Python 3, else the toolkit's `efx.cmd` / `efx.sh`); its `SYNC ...` line appears in your context; don't run it again. Other agents (Codex): run `bash .claude/hooks/sync_skills.sh` from the repo root (on Windows without bash: `agent-toolkit\tools\efx.cmd sync_skills.py --write`). It checks every pointer in `.claude/skills/` and `.agents/skills/` against `agent-toolkit/skills/` and `skills/` and fixes what is missing, stale or removed (`SYNC OK` = nothing to do). This is the only allowed edit to `.claude/` and `.agents/`. If the sync prints `SYNC FIXED`, tell the user what changed; if it also says to restart, ask the user to restart the session. Mid-session, when the user says `resync skills`, run the command yourself. When `agent-toolkit/` moves to a newer commit, or an `evsoc-*` skill is added, renamed or its description changes, the sync rewrites pointers: commit them in the same change, never revert them.
- **Read-only unless the user asks otherwise:** `agent-toolkit/` (moved to a newer toolkit commit only with `git submodule update --remote agent-toolkit`, never edited in place), `.claude/`, `.agents/`. If a toolkit skill or tool is wrong, work around it, tell the user what was wrong, and point them to the issue tracker (§6).
- **`skills/` belongs to EVSoC:** when a change alters a procedure an `evsoc-*` skill describes (registers, DMA formulas, resolution steps, files), update the skill in the same change, as for `docs/`. New EVSoC skills go in `skills/<name>/SKILL.md` with an `evsoc-` name equal to the folder; then run the sync.
- Where a toolkit skill covers a step, use its tools, not hand-written commands.
