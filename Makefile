CROSS_COMPILE ?= riscv64-unknown-elf-
TOOLPREFIX    ?= $(CROSS_COMPILE)
LD_IS_LLD     ?= y

OPENSBI := opensbi
XV6     := xv6-riscv-snu
FW      := $(OPENSBI)/build/platform/generic/firmware/fw_dynamic.bin
KERNEL  := $(XV6)/kernel/kernel
FSIMG   := $(XV6)/fs.img
PAYLOAD := $(XV6)/payload.bin
DTB     := board.dtb
ITS     := fit_dynamic.its
ITB     := fw_dynamic.itb

# fs.img is read in place at RAMDISK = KERNBASE + 0x40000
RAMDISK := 0x80240000

.PHONY: all firmware guest qemu gdb flash clean

all: $(ITB)

firmware:
	$(MAKE) -C $(OPENSBI) PLATFORM=generic CROSS_COMPILE=$(CROSS_COMPILE) LD_IS_LLD=$(LD_IS_LLD)

guest:
	$(MAKE) -C $(XV6) GRADING=1 TOOLPREFIX=$(TOOLPREFIX) kernel/kernel fs.img

$(FW): | firmware
$(KERNEL) $(FSIMG): | guest

$(PAYLOAD): $(KERNEL) $(FSIMG)
	$(TOOLPREFIX)objcopy -O binary --pad-to $(RAMDISK) $(KERNEL) $(XV6)/kernel.bin
	cat $(XV6)/kernel.bin $(FSIMG) > $@

$(ITB): $(FW) $(PAYLOAD) $(DTB) $(ITS)
	dtc -I dts -O dtb -p 0x1000 -o $@ $(ITS)
	@sectors=$$(( ($$(wc -c < $@) + 511) / 512 )); \
	 echo "-> $@ ($$sectors sectors)"; \
	 [ $$sectors -le 8192 ] || echo "WARNING: over loader2 cap (8192 sectors)!"

qemu: firmware guest
	@load="-device loader,file=$(FSIMG),addr=$(RAMDISK)"; \
	 if [ -f $(XV6)/swap.img ]; then \
	   sz=$$(( ($$(wc -c < $(FSIMG)) + 4095) / 4096 * 4096 )); \
	   load="$$load -device loader,file=$(XV6)/swap.img,addr=$$(printf 0x%x $$(($(RAMDISK) + sz)))"; \
	 fi; \
	 qemu-system-riscv64 -machine virt -bios $(FW) -kernel $(KERNEL) $$load -m 256M -smp 4 -nographic

gdb: firmware guest
	qemu-system-riscv64 -machine virt -bios $(FW) -kernel $(KERNEL) \
	  -device loader,file=$(FSIMG),addr=$(RAMDISK) -m 256M -smp 4 -nographic -gdb tcp::1234 -S

flash: $(ITB)
	@[ -n "$(DEV)" ] || { echo "set DEV to the loader2 partition (macOS /dev/rdiskNsM, Linux /dev/sdXN or /dev/mmcblkNpM)"; exit 1; }
ifeq ($(shell uname -s),Darwin)
	@case "$(DEV)" in *s[0-9]*) ;; *) echo "DEV must be a partition slice (…sN), not a whole disk"; exit 1;; esac
	@disk=$$(echo "$(DEV)" | sed -E 's|/dev/r?disk([0-9]+)s[0-9]+|/dev/disk\1|'); \
	 echo "==> unmounting $$disk"; diskutil unmountDisk "$$disk"; \
	 echo "==> writing $(ITB) -> $(DEV)"; sudo dd if=$(ITB) of=$(DEV) bs=512 conv=notrunc; \
	 sync; \
	 echo "==> ejecting $$disk"; diskutil eject "$$disk"
else
	@case "$(DEV)" in *[0-9]p[0-9]*|*sd[a-z][0-9]*) ;; *) echo "DEV must be a partition (e.g. /dev/sdb2 or /dev/mmcblk0p2), not a whole disk"; exit 1;; esac
	@disk=$$(echo "$(DEV)" | sed -E 's|(/dev/(mmcblk|nvme[0-9]+n)[0-9]+)p[0-9]+|\1|; s|(/dev/sd[a-z])[0-9]+|\1|'); \
	 echo "==> unmounting $(DEV)"; sudo umount "$(DEV)" 2>/dev/null || true; \
	 echo "==> writing $(ITB) -> $(DEV)"; sudo dd if=$(ITB) of=$(DEV) bs=512 conv=notrunc oflag=direct 2>/dev/null || sudo dd if=$(ITB) of=$(DEV) bs=512 conv=notrunc; \
	 sync; \
	 echo "==> ejecting $$disk"; sudo eject "$$disk" 2>/dev/null || true
endif

clean:
	$(MAKE) -C $(OPENSBI) clean
	$(MAKE) -C $(XV6) clean
	rm -f $(XV6)/kernel.bin $(PAYLOAD) $(ITB)
