---
name: evsoc-accelerator
description: "Replace or extend the EVSoC hardware accelerator (Sobel, dilation, erosion) with your own image operator, keeping the AXI registers, DMA lengths and firmware in step. Use when adding, changing or debugging a hardware accelerator in cam_single or cam_dual."
---

# evsoc-accelerator

Plug your own image operator into the EVSoC accelerator slot, or change the existing one, without breaking the
register map or the DMA contract. Background: `docs/image-processing.md`; contracts: `docs/hw-sw-integration.md`.

## Before you start
- Ask which design and boards: `cam_single` (all boards) or `cam_dual` (T120 only, uses `hw_accel_*_dual_cam.v`).
  Never edit the `_dual_cam` files for single-camera work, or the single-camera files for `cam_dual`.
- Ask what the operator needs as input. The slot feeds **8-bit grayscale** (`dma_rdata[7:0]`) through DMA ch 4
  and writes `{8'd0, Y, Y, Y}` back through ch 3. Colour input or a different output format is a bigger change:
  say so and agree it with the user first.
- List every project folder that gets the change. `source/hw_accel/` files are identical copies across the
  `cam_single` folders, so a fix usually belongs in all of them (`grep -rn` the module name).

## Steps
1. **RTL.** Keep `hw_accel_wrapper.v` and its ports, the DMA FIFO handshake and the per-frame reset
   (`rst_after_each_frame`). Add your operator next to the existing ones and select it in `hw_accel.v`
   (mode mux), or replace one of the 3x3 window operators.
2. **Registers.** Append new registers after the last decoded offset in `hw_accel_wrapper.v`
   (`axi_slave_waddr[5:2]`); never renumber. Then add the offset to `axi4_hw_accel.h`, then use it in `main.c`.
   A new `hw_accel_mode` value needs all three too.
3. **DMA input length.** Line-buffer operators need extra input to flush: the existing formulas are
   `((W*H) + (W + 1)) * 4` (Sobel) and `((W*H) + (2*W + 2)) * 4` (Sobel + dilation/erosion) bytes on ch 4;
   ch 3 is always `(W*H) * 4`. If your operator's latency differs, add its formula next to these in the `_demo`
   apps and in `docs/dma-configuration.md`; never change the existing ones. A wrong length hangs ch 3 or shifts
   the image.
4. **Firmware order** (copy from `evsoc_ispExample_demo`): write threshold and mode registers, start MM2S ch 4,
   start S2MM ch 3, pulse `hw_accel_dma_init_done` (reg 2), wait for both channels, `data_cache_invalidate_all()`.
5. **Clock domains.** The datapath runs on the accelerator clock, the register port on the SoC clock. New
   settings registers need the same double synchroniser as `sobel_thresh_val` and `hw_accel_mode`
   (skill efinity-cdc).
6. **Check.** Skill efinity-rtl-lint, then build (root `AGENTS.md` §3) and check timing. Report resource and
   timing changes only from that build. On the board, only the UART can be checked: say the display result is
   unverified.
7. **Docs.** Update `docs/image-processing.md` (files, modes, registers) and `docs/hw-sw-integration.md` in the
   same change.

## Traps
- Feed the accelerator grayscale: camera `rgb_gray = 1` (buffer `CAM_START_ADDR`) or the software result in
  `GRAYSCALE_START_ADDR`. Demo mode `c` feeds it the R byte of an RGB frame (a known discrepancy in
  `docs/application-flow.md`): don't copy that path.
- `axi_interrupt` is tied to 0 (`hw_accel_axi4.v`); completion is polled through the DMA, not the accelerator.
- Register 7 (`debug_dma_out_status`) is in the header but not decoded in RTL: it reads 0.
