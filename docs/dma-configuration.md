# DMA configuration (firmware)

> Covers both designs: the single-camera ISP design (`cam_single/`, all boards) first, then [Dual camera](#dual-camera-cam_dual) (`cam_dual/`, T120 only), which lists only what differs.

API: `dmasg.h` from the generated Sapphire driver folder (see the [DMA Controller Core UG](https://www.efinixinc.com/support/docsdl.php?s=ef&pn=DMA-CORE)). Base: `DMASG_BASE` = `IO_APB_SLAVE_1_INPUT`.

## Initialisation (`dma.c: dma_init()`)

```c
plic_set_threshold(BSP_PLIC, BSP_PLIC_CPU_0, 0);
plic_set_enable  (BSP_PLIC, BSP_PLIC_CPU_0, PLIC_DMASG_CHANNEL, 1);   // userInterruptA
plic_set_priority(BSP_PLIC, PLIC_DMASG_CHANNEL, 1);
csr_write(mtvec, trap_entry); csr_set(mie, MIE_MEIE); mstatus |= MPP | MIE;
```

Then `main.c` sets `dmasg_priority(DMASG_BASE, ch, 0, 0)` for the camera, display and accelerator channels.

## Channels (`dmasg_config.h`)

| Macro | Ch | Direction | Used by |
|---|---|---|---|
| `DMASG_CAM1_S2MM_CHANNEL` | 0 | stream → memory | camera |
| `DMASG_CAM2_S2MM_CHANNEL` | 1 | stream → memory | unused in cam_single |
| `DMASG_DISPLAY_MM2S_CHANNEL` | 2 | memory → stream | display |
| `DMASG_HW_ACCEL_S2MM_CHANNEL` | 3 | stream → memory | accelerator output |
| `DMASG_HW_ACCEL_MM2S_1_CHANNEL` | 4 | memory → stream | accelerator input |
| `DMASG_HW_ACCEL_MM2S_2_CHANNEL` | 5 | memory → stream | unused in cam_single (T120 RTL only) |

All `*_PORT` = 0.

## Buffers (`board_config.h`)

| Macro | T120 / Ti125 / Ti180 | Ti60 (HyperRAM) | Holds |
|---|---|---|---|
| `CAM_START_ADDR` | `0x01000000` | `0x00100000` | camera frame (also colour-bar test image) |
| `GRAYSCALE_START_ADDR` | `0x02000000` | `0x00500000` | software grayscale |
| `SOBEL_START_ADDR` | `0x03000000` | `0x00900000` | accelerator / software Sobel output |

Each buffer needs `FRAME_WIDTH*FRAME_HEIGHT*4` bytes and an 8-byte-aligned start. Buffers live in the external-memory window (`SYSTEM_DDR_BMB` in `soc.h`) and must not overlap the program image or each other. Addresses differ per app/board — copy from the same app in the same project.

## Starting transfers (from `evsoc_ispExample_demo`)

```c
// Camera → memory (S2MM), one frame
dmasg_input_stream (DMASG_BASE, DMASG_CAM1_S2MM_CHANNEL, DMASG_CAM1_S2MM_PORT, 1, 0);
dmasg_output_memory(DMASG_BASE, DMASG_CAM1_S2MM_CHANNEL, CAM_START_ADDR, 16);
dmasg_direct_start (DMASG_BASE, DMASG_CAM1_S2MM_CHANNEL, (FRAME_WIDTH*FRAME_HEIGHT)*4, 0);
// then APB reg 4 pulse (cam_dma_init_done) and APB reg 2 pulse (trigger)

// Memory → display (MM2S), self-restart = 1 in the basic app
dmasg_input_memory (DMASG_BASE, DMASG_DISPLAY_MM2S_CHANNEL, CAM_START_ADDR, 16);
dmasg_output_stream(DMASG_BASE, DMASG_DISPLAY_MM2S_CHANNEL, DMASG_DISPLAY_MM2S_PORT, 0, 0, 1);
dmasg_direct_start (DMASG_BASE, DMASG_DISPLAY_MM2S_CHANNEL, (FRAME_WIDTH*FRAME_HEIGHT)*4, 1);
```

Accelerator (after writing accel regs 0 and 1):

| Mode | MM2S ch 4 length (bytes) | S2MM ch 3 length (bytes) |
|---|---|---|
| Sobel (`hw_accel_mode` 0) | `((W*H) + (W + 1)) * 4` | `(W*H) * 4` |
| Sobel + dilation/erosion (1, 2) | `((W*H) + (2*W + 2)) * 4` | `(W*H) * 4` |

Then pulse accel reg 2 (`dma_wr_init_done`). The extra MM2S data flushes the line buffers; a wrong length hangs the S2MM channel or shifts the image. Copy these formulas, never derive new ones.

## Monitoring completion

- **Polling (default):** `while (dmasg_busy(DMASG_BASE, ch));`
- **Interrupt:** `dmasg_interrupt_config(DMASG_BASE, ch, DMASG_CHANNEL_INTERRUPT_CHANNEL_COMPLETION_MASK)` before `dmasg_direct_start`, set the matching `*_active` flag; `externalInterrupt()` checks each active channel with `dmasg_busy()`, clears its interrupt config and flag. All channels share one PLIC line. Example: README FAQ 9 (display re-trigger) and `_demo` (UART-driven mode changes re-trigger the display).

## Cache coherency

The CPU data cache is not coherent with DMA. After a DMA write that the CPU will read, call `data_cache_invalidate_all()` (`vexriscv.h`) — every app does so after each wait. Before a DMA read of data the CPU wrote (e.g. software grayscale or the colour bar), the CPU writes must have reached memory. The apps do no explicit flush there; check the data-cache write policy in the Sapphire RV32 UG before relying on this in new code or after changing cache settings.

---

## Dual camera (`cam_dual`)

Same API and init as single-cam (`dmasg.h`, `dma_init()` in `dma.c`; see the single-camera sections above for the call semantics, interrupt mode and cache rules).

### Channels and buffers

| Macro | Ch | Dir | Memory side |
|---|---|---|---|
| `DMASG_CAM1_S2MM_CHANNEL` | 0 | S2MM | `CAM1_START_ADDR` `0x01000000` |
| `DMASG_CAM2_S2MM_CHANNEL` | 1 | S2MM | `CAM2_START_ADDR` `0x02000000` |
| `DMASG_DISPLAY_MM2S_CHANNEL` | 2 | MM2S | `HW_ACCEL_START_ADDR` (or a camera buffer for debugging) |
| `DMASG_HW_ACCEL_S2MM_CHANNEL` | 3 | S2MM | `HW_ACCEL_START_ADDR` `0x03000000` |
| `DMASG_HW_ACCEL_MM2S_1_CHANNEL` | 4 | MM2S | source 1 (normally `CAM1_START_ADDR`) |
| `DMASG_HW_ACCEL_MM2S_2_CHANNEL` | 5 | MM2S | source 2 (normally `CAM2_START_ADDR`) |

Each buffer is `1280*720*4` bytes, 8-byte aligned, inside `SYSTEM_DDR_BMB`, non-overlapping.

### Per-frame sequence (from `evsoc_dualCam`)

```c
// capture both
dmasg_input_stream (DMASG_BASE, DMASG_CAM1_S2MM_CHANNEL, DMASG_CAM1_S2MM_PORT, 1, 0);
dmasg_output_memory(DMASG_BASE, DMASG_CAM1_S2MM_CHANNEL, CAM1_START_ADDR, 16);
dmasg_direct_start (DMASG_BASE, DMASG_CAM1_S2MM_CHANNEL, (FRAME_WIDTH*FRAME_HEIGHT)*4, 0);
/* same for CAM2 on ch1 → CAM2_START_ADDR */
// APB: pulse reg 4, pulse reg 8, pulse reg 2, pulse reg 6
while (dmasg_busy(DMASG_BASE, DMASG_CAM1_S2MM_CHANNEL) || dmasg_busy(DMASG_BASE, DMASG_CAM2_S2MM_CHANNEL));
data_cache_invalidate_all();

// merge
dmasg_direct_start(DMASG_BASE, DMASG_HW_ACCEL_MM2S_1_CHANNEL, ((FRAME_WIDTH*FRAME_HEIGHT) + (FRAME_WIDTH + 1))*4, 0);
dmasg_direct_start(DMASG_BASE, DMASG_HW_ACCEL_MM2S_2_CHANNEL, ((FRAME_WIDTH*FRAME_HEIGHT) + (FRAME_WIDTH + 1))*4, 0);
dmasg_direct_start(DMASG_BASE, DMASG_HW_ACCEL_S2MM_CHANNEL,   (FRAME_WIDTH*FRAME_HEIGHT)*4, 0);
// AXI: pulse accel reg 3 (dma_wr_init_done), wait ch3/4/5, invalidate
```

(Each `direct_start` is preceded by its `dmasg_input_*` / `dmasg_output_*` call; copy them from `main.c`.)

### Rules

- Lengths: copy the formulas above from `evsoc_dualCam` / `_demo`; never derive new ones. The MM2S `+ (W + 1)` flush applies to both inputs in every mode.
- Display DMA self-restarts (`direct_start(..., 1)`) in `evsoc_dualCam`.
- Wait for **both** cameras before starting the merge, and for all three accelerator channels before re-using buffers.
- Interrupt mode: six `*_active` flags in `main.c`; all channels share `PLIC_DMASG_CHANNEL`.
