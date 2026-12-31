---
name: evsoc-dma
description: "Move EVSoC frame buffers or change DMA transfers safely: buffer addresses in board_config.h, channel use, transfer lengths, arm order and cache invalidation. Use when adding a buffer, changing where frames live, adding a DMA stream, or when a DMA channel hangs."
---

# evsoc-dma

Change frame buffers or DMA transfers in EVSoC firmware without hanging a channel. Background:
`docs/dma-configuration.md` (firmware), `docs/dma-controller.md` (RTL channel map).

## Channels (single camera)
| Ch | Macro | Direction | Use |
|---|---|---|---|
| 0 | `DMASG_CAM1_S2MM_CHANNEL` | stream -> memory | camera |
| 2 | `DMASG_DISPLAY_MM2S_CHANNEL` | memory -> stream | display |
| 3 | `DMASG_HW_ACCEL_S2MM_CHANNEL` | stream -> memory | accelerator output |
| 4 | `DMASG_HW_ACCEL_MM2S_1_CHANNEL` | memory -> stream | accelerator input |

Channels 1 and 5 are only wired in T120 RTL and used by `cam_dual`. A new stream needs RTL wiring in
`edge_vision_soc.v` and a new channel in the DMA IP: that is an RTL change, agree it with the user first.

## Buffers
1. Buffers are `CAM_START_ADDR`, `GRAYSCALE_START_ADDR` and `SOBEL_START_ADDR` in each app's `board_config.h`.
   Addresses differ per board (Ti60 uses HyperRAM) and per app: copy from the same app in the same project.
2. Each buffer needs `FRAME_WIDTH*FRAME_HEIGHT*4` bytes, an 8-byte-aligned start (the display needs all-ones
   `rkeep`), no overlap with the others, and must end inside the memory fitted on the board and start above the
   program image. `SYSTEM_DDR_BMB_SIZE` in the generated `soc.h` is the bus window (`0xe0000000` on Ti60), not
   the memory size: take the size from the board's memory part. Check the program image end in the app's linker
   output, not by guessing.
3. Update every app in the project that uses the buffer, and `docs/dma-configuration.md`.

## Transfers
- **Lengths** are in bytes: camera and accelerator output `(W*H)*4`; accelerator input
  `((W*H) + (W + 1))*4` for Sobel, `((W*H) + (2*W + 2))*4` with dilation/erosion. Copy these from the `_demo`
  apps; never derive new ones. A wrong length hangs the S2MM channel or shifts the image.
- **Arm order:** start the DMA channel, then pulse the matching `*_dma_init_done` register (APB reg 4 for the
  camera, accelerator reg 2; in `cam_dual` APB reg 4 for camera 1, reg 8 for camera 2, accelerator reg 3), then trigger. The RTL writer only starts on that rising edge.
- **Reset first (T120, Ti125, Ti180):** `Set_MipiRst` also resets the display and the stream side of every DMA
  channel. Pulse it before starting any channel; a display started earlier stops. **Never call it on Ti60:** it does
  not reset them there, and it clears `enable_cam` (APB reg 1 bit 1), which holds the camera in reset. Use the
  start-up sequence in the Ti60 `main.c` (reg 1 = 0, 2, then 3 after `cam0_init`).
- **Completion:** poll `dmasg_busy()` (default), or use the interrupt path shown in `_demo`; all channels share
  one PLIC line (`PLIC_DMASG_CHANNEL`).
- **Cache:** call `data_cache_invalidate_all()` after every DMA write the CPU will read. The CPU cache is not
  coherent with DMA.

## A channel hangs
1. Compare the length with the formulas above for the current `hw_accel_mode`.
2. Check the arm order and that `*_dma_init_done` was pulsed after the start.
3. Read the debug registers: APB reg 6 (FIFO flags), 7/8 (camera DMA FIFO counts), 9/10 (display), 11
   (`debug_cam_dma_status`); accelerator regs 0x10-0x18. In `cam_dual` they are APB regs 10-20 and accelerator regs
   0x14-0x28 (`docs/hw-sw-integration.md`, dual-camera section). Display underflow at start-up is expected.
4. Firmware stuck elsewhere: skill sapphire-riscv-debug.
