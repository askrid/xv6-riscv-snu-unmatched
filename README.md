# xv6-riscv-snu-unmatched

Run the `xv6-riscv-snu` teaching operating system on SiFive FU740-C000 chip with
minimal changes on the kernel. Forked OpenSBI is an M-mode trap-and-emulate
hypervisor.

Boot order: (1) SPL (2) U-Boot (3) OpenSBI (4) xv6

`usertests` passed.

## Diff

`opensbi/`
- Allow xv6 to run (virtual) M-mode instructions via trap-and-emulate.
- `sstc` timer emulation, with the FU740 1 MHz `mtime` timebase scaled to match
  the 10 MHz xv6 assumes.
- PMP trap for MMIO e.g., CLINT and UART.

`xv6-riscv-snu/`
- Move `_entry` from 0x80000000 to 0x80200000 since the firmware is loaded
first.
- `fs.img` is read at `RAMDISK` with a simple ramdisk driver.
- Handle setting PTE `A`/`D` bits since the harts fault instead of updating them
  in hardware.
- Synchronous `uartwrite` as the console raises no TX interrupt.

## Build

Need `riscv-gnu-toolchain`, `lld`, `dtc`, and `qemu` (optional).

```sh
make            # Package fw_dynamic.itb FIT image.
make qemu       # Boot the firmware and guest on qemu.
```

The FIT image packs OpenSBI, `payload.bin` (`kernel.bin` + `fs.img`), and the
board devicetree.

## Flash SD card

The image is written to the **loader2** partition (GPT type
`2E54B353-1271-4842-806F-E436D6AF6985`).

```sh
make flash DEV=/dev/xxx   # unmount, dd, eject
```

You can get the original SD card data
[here](https://github.com/askrid/xv6-riscv-snu-unmatched/releases/tag/v0.0.1).
