# DMA controller (RTL)

> Covers both designs: the single-camera ISP design (`cam_single/`, all boards) first, then [Dual camera](#dual-camera-cam_dual) (`cam_dual/`, T120 only), which lists only what differs.

`ip/dma/dma.v` is a pre-generated Efinix DMA Controller IP (scatter-gather "dmasg"; see the [DMA Controller Core UG](https://www.efinixinc.com/support/docsdl.php?s=ef&pn=DMA-CORE)). Do not edit or regenerate it unless asked. Firmware programs it through APB slave 1 using `dmasg.h` from the generated BSP.

## Channel map

| Ch | Direction | Width | Stream clock (T120 / Ti60 / Ti125 / Ti180) | Connected to | Firmware macro (`dmasg_config.h`) |
|---|---|---|---|---|---|
| 0 | S2MM (stream → memory) | 64 | `mipi_pclk` / `i_mipi_rx_pclk` / `i_pixel_clk` / `i_pixel_clk` | camera `cam_dma_w*` | `DMASG_CAM1_S2MM_CHANNEL` |
| 1 | T120: S2MM, Titanium: MM2S tied off (`dat1_o_clk = 0`) | 64 | T120 `mipi_pclk` | T120: `u_cam2` (unused in single-cam) | `DMASG_CAM2_S2MM_CHANNEL` |
| 2 | MM2S (memory → stream) | 64 | `tx_slowclk` / `i_sysclk_div_2` / `w_hdmi_clk` / `w_hdmi_clk` | display | `DMASG_DISPLAY_MM2S_CHANNEL` |
| 3 | S2MM | 32 | `axi_clk` / `i_systemClk` / `i_soc_clk` / `i_soc_clk` | accelerator output | `DMASG_HW_ACCEL_S2MM_CHANNEL` |
| 4 | MM2S | 32 | same as ch 3 | accelerator input | `DMASG_HW_ACCEL_MM2S_1_CHANNEL` |
| 5 | MM2S (T120 only) | 32 | `axi_clk` | accelerator input 2 (`hw_accel_dma2_rready` tied 0 when `!DUAL_CAM`) | `DMASG_HW_ACCEL_MM2S_2_CHANNEL` |

All ports use `PORT 0`. `tkeep` on S2MM inputs is all-ones while valid (`{8{wvalid}}` / `{4{wvalid}}`), so buffers must be 8-byte aligned (`main.c` comment).

## Memory side

| Board | DMA memory port | Width | Core clock |
|---|---|---|---|
| T120 | DDR port B (`io_ddrB_*`), AXI IDs `0xE0` (arw) / `0xE1` (w) | 256 | `dma_clk` |
| Ti60 | `axi_interconnect` slave 1 → HyperRAM | see `edge_vision_soc.v` | `i_hbramClk` |
| Ti125 | DDR3L via AXI | see `edge_vision_soc.v` | `i_sys_clk` |
| Ti180 | DDR AXI1 (`ddr_inst_*_1`) | 512 | `i_axi0_mem_clk` |

The CPU has its own memory port, so DMA traffic and CPU accesses meet only in the memory controller (or the Ti60 interconnect). CPU caches are **not** coherent with DMA — see `dma-configuration.md`.

## Control and interrupts

- APB3 control: `ctrl_PADDR = io_apbSlave_1_PADDR[13:0]`, clock `soc_clk` (T120) / `peripheralClk` (Titanium), reset `io_systemReset`.
- `ctrl_interrupts[5:0]` (one per channel) are ORed into `userInterruptA`. Firmware must read `dmasg_busy()` per channel to find which one finished.

## Transfer lengths (must match RTL counters)

| Channel | Bytes per `dmasg_direct_start` | RTL counterpart |
|---|---|---|
| 0 camera | `FRAME_WIDTH*FRAME_HEIGHT*4` | `cam_picam_v2.DMA_TRANSFER_LENGTH = W*H/2` beats of 8 bytes |
| 2 display | `FRAME_WIDTH*FRAME_HEIGHT*4` | display FIFO/timing |
| 3 accel out | `FRAME_WIDTH*FRAME_HEIGHT*4` | `hw_accel_wrapper.DMA_TRANSFER_LENGTH = W*H` beats of 4 bytes |
| 4 accel in, Sobel | `(W*H + W + 1)*4` | extra data flushes the 3×3 line buffers |
| 4 accel in, Sobel+dilation/erosion | `(W*H + 2*W + 2)*4` | two cascaded 3×3 windows |

Copy these formulas from `evsoc_ispExample_demo` / `_demo2`; never derive new ones.

---

## Dual camera (`cam_dual`)

`ip/dma/dma.v` — pre-generated Efinix DMA Controller IP ([DMA Controller Core UG](https://www.efinixinc.com/support/docsdl.php?s=ef&pn=DMA-CORE)); don't edit or regenerate unless asked. Control via APB slave 1 (`io_apbSlave_1_PADDR[13:0]`, `soc_clk`), memory via DDR port B (256-bit, AXI IDs `0xE0`/`0xE1`, `dma_clk`). All six channels are used.

| Ch | Dir | Width | Stream clock | Connected to | Firmware macro |
|---|---|---|---|---|---|
| 0 | S2MM | 64 | `mipi_pclk` | camera 1 | `DMASG_CAM1_S2MM_CHANNEL` |
| 1 | S2MM | 64 | `mipi_pclk` | camera 2 | `DMASG_CAM2_S2MM_CHANNEL` |
| 2 | MM2S | 64 | `tx_slowclk` | display | `DMASG_DISPLAY_MM2S_CHANNEL` |
| 3 | S2MM | 32 | `axi_clk` | accelerator output | `DMASG_HW_ACCEL_S2MM_CHANNEL` |
| 4 | MM2S | 32 | `axi_clk` | accelerator input 1 (`dma1_*`) | `DMASG_HW_ACCEL_MM2S_1_CHANNEL` |
| 5 | MM2S | 32 | `axi_clk` | accelerator input 2 (`dma2_*`) | `DMASG_HW_ACCEL_MM2S_2_CHANNEL` |

`ctrl_interrupts[5:0]` ORed into `userInterruptA` (one PLIC line). S2MM `tkeep` is all-ones while valid → buffers 8-byte aligned.

### Transfer lengths

| Channel | Bytes | RTL counterpart |
|---|---|---|
| 0, 1 camera | `W*H*4` | `DMA_TRANSFER_LENGTH = W*H/2` (64-bit beats) per camera |
| 2 display | `W*H*4` | display timing |
| 3 accel out | `W*H*4` | `hw_accel_wrapper_dual_cam.DMA_TRANSFER_LENGTH = W*H` (32-bit beats) |
| 4, 5 accel in | `(W*H + W + 1)*4` each | flush of the Sobel 3×3 line buffers (used in every mode) |

Copy these from `evsoc_dualCam` / `evsoc_dualCam_demo`; never derive new ones.

### Bandwidth note

Per merged frame the DMA moves two camera frames in, two accelerator input frames out, one accelerator output frame in, plus continuous display reads — all on DDR port B. `dma_clk` differs between the F324 and F576 projects (see SDC); keep each project's value.
