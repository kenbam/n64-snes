# Based on n64.mk from libdragon
.DEFAULT_GOAL := all

PROJ_NAME := sodium64
BUILD_DIR := build
SRC_DIRS := src
PROFILE ?= 0
HW_PROFILE ?= 0
HW_PROFILE_WARMUP ?= 2
REMOTE ?= 0
# 1 or 2: a build for n64-emulab, see src/lab.S
LAB ?= 0
LAB_COMMIT ?= $(shell git rev-parse HEAD 2>/dev/null || echo 0000000000000000000000000000000000000000)
LAB_DIRTY ?= $(shell test -z "$$(git status --porcelain -uno 2>&1)"; echo $$?)
ifeq ($(REMOTE),1)
ifneq ($(PROFILE)$(HW_PROFILE),00)
$(error REMOTE is a separate retired-frame bench, not a PROFILE/HW_PROFILE build)
endif
ifeq ($(origin PROJ_NAME),file)
PROJ_NAME := sodium64-usb-bench
endif
ifeq ($(origin BUILD_DIR),file)
BUILD_DIR := build_usb_bench
endif
endif

# Real-N64 M0 profiling is a specialization of the statistical PROFILE build.
ifeq ($(HW_PROFILE),1)
PROFILE := 1
endif

# Sort by byte value. The order of plain wildcard depends on the locale of the
# machine, and the link order decides where the code lands in the cache.
SFILES := $(sort $(foreach dir,$(SRC_DIRS),$(wildcard $(dir)/*.S)))
HFILES := $(foreach dir,$(SRC_DIRS),$(wildcard $(dir)/*.h))
OFILES := $(patsubst %.S,$(BUILD_DIR)/%.o,$(SFILES))
# Fit both the clip overlay and VRAM producer before page-aligned SRAM.
CLIP_OBJ := $(BUILD_DIR)/src/rsp_clip.o
MEM_OBJ := $(BUILD_DIR)/src/memory.o
BEFORE_RAM := $(CLIP_OBJ) $(BUILD_DIR)/src/vram_copy.o $(BUILD_DIR)/src/zzz_dsp1_read_pair.o
OFILES := $(subst $(MEM_OBJ),$(BEFORE_RAM) $(MEM_OBJ),$(filter-out $(BEFORE_RAM),$(OFILES)))
ifeq ($(REMOTE),1)
OFILES += $(BUILD_DIR)/src/remote_control_c.o
endif
# These lie in the upper 4 MB, together with the C code. See src/upper/memory.ld
UPPER_OBJS := $(patsubst %,$(BUILD_DIR)/src/%.o,upper math skip mosaic/hook cx4/hook sub_screen rsp_math rsp_combine)
# New code comes last, so that the core keeps its addresses.
LAST_OBJS := $(BUILD_DIR)/src/rom_memory.o $(BUILD_DIR)/src/audio_ports.o $(BUILD_DIR)/src/dma_time.o $(BUILD_DIR)/src/hires.o $(BUILD_DIR)/src/black.o $(BUILD_DIR)/src/voice_state.o $(BUILD_DIR)/src/end_branch.o $(BUILD_DIR)/src/zz_dma_pair_mapped.o $(BUILD_DIR)/src/zzzz_m7_exterior.o $(BUILD_DIR)/src/mosaic.o $(BUILD_DIR)/src/zzzzz_suffix_extent.o $(BUILD_DIR)/src/zzzzzz_m7_gather.o $(BUILD_DIR)/src/zzzzzzz_dma_cgram.o $(BUILD_DIR)/src/zzzzzzz_mode7_cold.o
OFILES := $(filter-out $(BUILD_DIR)/src/lab.o $(UPPER_OBJS) $(BUILD_DIR)/src/rsp_hires.o $(BUILD_DIR)/src/rsp_black.o $(BUILD_DIR)/src/rsp_columns.o $(BUILD_DIR)/src/rsp_mosaic.o $(BUILD_DIR)/src/columns.o $(LAST_OBJS),$(OFILES)) $(LAST_OBJS)
# This one fills the room that rsp_mode7.o leaves, see SLOTS.
OFILES := $(subst $(BUILD_DIR)/src/rsp_mode7.o,$(BUILD_DIR)/src/rsp_mode7.o $(BUILD_DIR)/src/columns.o,$(OFILES))
# With 8 MB of memory color math runs on the RSP. OLD_MATH=1 builds without it. The remote
# and profile builds use its memory
ifneq ($(filter 1,$(REMOTE) $(PROFILE)),)
OLD_MATH := 1
endif
UPPER_FLAGS := -DOLD_SOUND
# ALL_PICTURES=1 never skips one, see src/math/skip.c
ifeq ($(ALL_PICTURES),1)
UPPER_FLAGS += -DALL_PICTURES
endif
ifneq ($(OLD_MATH),1)
OFILES += $(patsubst %,$(BUILD_DIR)/src/%.o,upper upper/jobs math math/color_math skip math/skip mosaic/hook mosaic/mode7 cx4/hook cx4/cx4 cx4/translate cx4/setup rsp_math rsp_combine sub_screen)
endif
ifneq ($(LAB),0)
OFILES += $(BUILD_DIR)/src/lab.o
$(PROJ_NAME).z64: $(BUILD_DIR)/lab.dfs
endif

N64_ROM_TITLE = "$(PROJ_NAME)"
N64_ROM_SAVETYPE = sram256k

# Override this to use a toolchain installed separately from libdragon
N64_GCCPREFIX ?= $(N64_INST)
N64_ROOTDIR = $(N64_INST)
N64_BINDIR = $(N64_ROOTDIR)/bin
N64_INCLUDEDIR = $(N64_ROOTDIR)/mips64-elf/include
N64_LIBDIR = $(N64_ROOTDIR)/mips64-elf/lib
N64_GCCPREFIX_TRIPLET = $(N64_GCCPREFIX)/bin/mips64-elf-

COMMA := ,

N64_CC = $(N64_GCCPREFIX_TRIPLET)gcc
N64_CXX = $(N64_GCCPREFIX_TRIPLET)g++
N64_AS = $(N64_GCCPREFIX_TRIPLET)as
N64_AR = $(N64_GCCPREFIX_TRIPLET)ar
N64_LD = $(N64_GCCPREFIX_TRIPLET)ld
N64_OBJCOPY = $(N64_GCCPREFIX_TRIPLET)objcopy
N64_OBJDUMP = $(N64_GCCPREFIX_TRIPLET)objdump
N64_SIZE = $(N64_GCCPREFIX_TRIPLET)size
N64_NM = $(N64_GCCPREFIX_TRIPLET)nm
N64_STRIP = $(N64_GCCPREFIX_TRIPLET)strip

N64_CHKSUM = $(N64_BINDIR)/chksum64
N64_ED64ROMCONFIG = $(N64_BINDIR)/ed64romconfig
N64_MKDFS = $(N64_BINDIR)/mkdfs
N64_TOOL = $(N64_BINDIR)/n64tool
N64_SYM = $(N64_BINDIR)/n64sym
N64_ELFCOMPRESS = $(N64_BINDIR)/n64elfcompress
N64_AUDIOCONV = $(N64_BINDIR)/audioconv64
N64_MKSPRITE = $(N64_BINDIR)/mksprite

N64_ASFLAGS = -mtune=vr4300 -march=vr4300 -Wa,--fatal-warnings
N64_RSPASFLAGS = -march=mips1 -mabi=32 -Wa,--fatal-warnings
N64_LDFLAGS = -L$(N64_LIBDIR) -Tsrc/cpu_layout.ld -Tn64.ld -Tsrc/mode7_memory.ld -Tsrc/cpu_place.ld --gc-sections
ifeq ($(REMOTE),1)
N64_ASFLAGS += -DSODIUM64_REMOTE=1
N64_LDFLAGS += -Tsrc/usb_bench_memory.ld
endif
N64_TOOLFLAGS = --title $(N64_ROM_TITLE)
N64_ED64ROMCONFIGFLAGS = --savetype $(N64_ROM_SAVETYPE) --regionfree

ifeq ($(PROFILE),1)
N64_ASFLAGS += -DSODIUM64_PROFILE=1
N64_LDFLAGS += -Tsrc/profile_memory.ld
endif
ifeq ($(HW_PROFILE),1)
N64_ASFLAGS += -DSODIUM64_HW_PROFILE=1 -DHW_PROFILE_WARMUP_SECONDS=$(HW_PROFILE_WARMUP)
endif

# OLD_CPU_TIME=1 leaves out the CPU cycles without a memory access, as the original does
ifeq ($(OLD_CPU_TIME),1)
N64_ASFLAGS += -DOLD_CPU_TIME
endif

# OLD_APU_PORTS=1 lets the audio CPU use its ports in the middle of a block, as the original does
ifeq ($(OLD_APU_PORTS),1)
N64_ASFLAGS += -DOLD_APU_PORTS
endif

N64_ASFLAGS += $(UPPER_FLAGS)
ifeq ($(OLD_MATH),1)
N64_ASFLAGS += -DNO_UPPER
else
# Where in the CPU's caches this code lies, see src/upper/memory.ld
UPPER_SHIFT ?= 8192
N64_LDFLAGS += --defsym=UPPER_SHIFT=$(UPPER_SHIFT) -Tsrc/upper/memory.ld
endif

ifneq ($(LAB),0)
N64_ASFLAGS += -DSODIUM64_LAB=$(LAB) -DLAB_DIRTY=$(LAB_DIRTY)
N64_ASFLAGS += -DLAB_COMMIT=$(shell echo $(LAB_COMMIT) | sed 's/../,0x&/g; s/,//')
endif

COMMA := ,

# Change the dependency chain of .z64 ROMs to use the N64 toolchain
%.z64: CC=$(N64_CC)
%.z64: CXX=$(N64_CXX)
%.z64: AS=$(N64_AS)
%.z64: LD=$(N64_LD)
%.z64: ASFLAGS+=$(N64_ASFLAGS)
%.z64: RSPASFLAGS+=$(N64_RSPASFLAGS)
%.z64: LDFLAGS+=$(N64_LDFLAGS)
%.z64: $(BUILD_DIR)/%.elf
	@echo "    [Z64] $@"
	$(N64_SYM) $< $<.sym
	cp $< $<.stripped
	$(N64_STRIP) -s $<.stripped
	$(if $(filter 1,$(OLD_MATH)),,$(N64_OBJCOPY) --change-section-address .upper=0x80240000 $<.stripped)
	$(N64_ELFCOMPRESS) -o $(dir $<) -c 1 $<.stripped
	@rm -f $@
	DFS_FILE="$(filter %.dfs, $^)"; \
	if [ -z "$$DFS_FILE" ]; then \
		$(N64_TOOL) $(N64_TOOLFLAGS) --toc --output $@ --align 256 $<.stripped --align 8 $<.sym; \
	else \
		$(N64_TOOL) $(N64_TOOLFLAGS) --toc --output $@ --align 256 $<.stripped --align 8 $<.sym --align 16 "$$DFS_FILE"; \
	fi
	if [ ! -z "$(strip $(N64_ED64ROMCONFIGFLAGS))" ]; then \
		$(N64_ED64ROMCONFIG) $(N64_ED64ROMCONFIGFLAGS) $@; \
	fi

# Assembly rule. We use .S for both RSP and MIPS assembly code, and we differentiate
# using the prefix of the filename: if it starts with "rsp", it is RSP ucode, otherwise
# it's a standard MIPS assembly file.
$(BUILD_DIR)/src/rsp_clip.o: Makefile
# Only the 1000 bytes that take the place of draw_bg. They lie in parts of rsp_mode7.o
# that are never loaded: two behind the first 1936 bytes of the text, one in the place
# of the data. src/columns.S fills the rest of the data's 4 KB, so nothing moves.
SLOTS := $(BUILD_DIR)/src/rsp_hires.bin $(BUILD_DIR)/src/rsp_black.bin $(BUILD_DIR)/src/rsp_columns.bin
$(BUILD_DIR)/src/rsp_mode7.o: $(SLOTS)
# This one lies in the data of rsp_main.o, in the place of a table that the renderer
# fills before it reads it.
MOSAIC_SLOT := $(BUILD_DIR)/src/rsp_mosaic.bin
$(BUILD_DIR)/src/rsp_main.o: $(MOSAIC_SLOT)
$(BUILD_DIR)/src/rsp_mosaic.bin: src/rsp_mosaic_slot.inc
$(BUILD_DIR)/src/rsp_%.bin: src/rsp_%.S src/rsp_main.S src/rsp_black_slot.inc src/defines.h Makefile
	@mkdir -p $(dir $@)
	@echo "    [RSP] $<"
	$(N64_CC) $(RSPASFLAGS) -L$(N64_LIBDIR) -nostartfiles -Wl,-Trsp.ld -Wl,--gc-sections -o $(basename $@).elf $<
	$(N64_OBJCOPY) -O binary -j .text $(basename $@).elf $(basename $@).text
	tail -c +937 $(basename $@).text | head -c 1000 > $@
# Append the affine overlay after the original DSP and PPU data.
$(BUILD_DIR)/src/rsp_zrows.o: Makefile
$(BUILD_DIR)/src/apu.o: src/cpu_layout.ld
$(BUILD_DIR)/src/apu_alu.o: src/cpu_lda16_dsp.inc
$(BUILD_DIR)/src/zzzzzzz_mode7_cold.o: src/m7_dirty.inc src/hdma_matrix.inc
$(BUILD_DIR)/src/ppu.o: src/scale_rows.inc src/mode7_memory.ld
$(BUILD_DIR)/%.o: %.S
	@mkdir -p $(dir $@)
	set -e; \
	FILENAME="$(notdir $(basename $@))"; \
	if case "$$FILENAME" in "rsp"*) true;; *) false;; esac; then \
		SYMPREFIX="$(subst .,_,$(subst /,_,$(basename $@)))"; \
		TEXTSECTION="$(basename $@).text"; \
		DATASECTION="$(basename $@).data"; \
		BINARY="$(basename $@).elf"; \
		echo "    [RSP] $<"; \
		$(N64_CC) $(RSPASFLAGS) -L$(N64_LIBDIR) -nostartfiles -Wl,-Trsp.ld -Wl,--gc-sections  -Wl,-Map=$(BUILD_DIR)/$(notdir $(basename $@)).map -o $@ $<; \
		mv "$@" $$BINARY; \
		$(N64_OBJCOPY) -O binary -j .text $$BINARY $$TEXTSECTION.bin; \
		$(N64_OBJCOPY) -O binary -j .data $$BINARY $$DATASECTION.bin; \
		if [ "$$FILENAME" = "rsp_mode7" ]; then truncate -s 1936 $$TEXTSECTION.bin; cat $(wordlist 1,2,$(SLOTS)) >> $$TEXTSECTION.bin; truncate -s 4096 $$TEXTSECTION.bin; cat $(lastword $(SLOTS)) > $$DATASECTION.bin; fi; \
		if [ "$$FILENAME" = "rsp_main" ]; then dd if=$(MOSAIC_SLOT) of=$$DATASECTION.bin bs=64 seek=1 conv=notrunc status=none; fi; \
		$(N64_OBJCOPY) -I binary -O elf32-bigmips -B mips4300 \
				--redefine-sym _binary_$${SYMPREFIX}_text_bin_start=$${FILENAME}_text_start \
				--redefine-sym _binary_$${SYMPREFIX}_text_bin_end=$${FILENAME}_text_end \
				--redefine-sym _binary_$${SYMPREFIX}_text_bin_size=$${FILENAME}_text_size \
				--set-section-alignment .data=8 \
				--rename-section .text=.data $$TEXTSECTION.bin $$TEXTSECTION.o; \
		$(N64_OBJCOPY) -I binary -O elf32-bigmips -B mips4300 \
				--redefine-sym _binary_$${SYMPREFIX}_data_bin_start=$${FILENAME}_data_start \
				--redefine-sym _binary_$${SYMPREFIX}_data_bin_end=$${FILENAME}_data_end \
				--redefine-sym _binary_$${SYMPREFIX}_data_bin_size=$${FILENAME}_data_size \
				--set-section-alignment .data=8 \
				--rename-section .text=.data $$DATASECTION.bin $$DATASECTION.o; \
		$(N64_SIZE) -G $$BINARY; \
		$(N64_LD) -relocatable $$TEXTSECTION.o $$DATASECTION.o -o $@; \
		if [ "$$FILENAME" = "rsp_zrows" ]; then $(N64_OBJCOPY) --rename-section .data=keep.data.zrows $@; fi; \
		case "$$FILENAME" in rsp_math|rsp_combine) $(N64_OBJCOPY) --rename-section .data=upper.$$FILENAME $@;; esac; \
		rm $$TEXTSECTION.bin $$DATASECTION.bin $$TEXTSECTION.o $$DATASECTION.o; \
	else \
		echo "    [AS] $<"; \
		$(CC) -c $(ASFLAGS) -o $@ $<; \
		if [ "$(@F)" = "zzz_dsp1_read_pair.o" ]; then $(N64_OBJCOPY) --rename-section keep.data.dsp1_read_pair=.data $@; fi; \
	fi

$(BUILD_DIR)/src/remote_control_c.o: src/remote_control.c src/remote_control.h Makefile
	@mkdir -p $(dir $@)
	$(N64_CC) -c -Os -std=c11 -march=vr4300 -mtune=vr4300 -mabi=o64 -mno-abicalls -fno-pic -G0 -ffreestanding -fno-builtin -fno-stack-protector -Wall -Wextra -Werror -o $@ $<

# C code in the upper 4 MB
define COMPILE_UPPER
	@mkdir -p $(dir $@)
	@echo "    [CC] $<"
	$(N64_CC) -c -O2 -std=gnu11 -march=vr4300 -mtune=vr4300 -mabi=o64 -mno-abicalls -fno-pic -G0 -ffreestanding -fno-builtin -fno-common -fno-stack-protector -fno-toplevel-reorder -Wall -Wextra -Werror $(UPPER_FLAGS) $(if $(filter-out 0,$(LAB)),-DSODIUM64_LAB) -o $@ $<
	$(N64_OBJCOPY) --rename-section .text=upper.text --rename-section .rodata=upper.rodata --rename-section .data=upper.data --rename-section .bss=upper.bss,alloc,load,data,contents $@
endef
$(BUILD_DIR)/src/rsp_math.o: src/rsp_main.S
$(BUILD_DIR)/src/upper.o $(BUILD_DIR)/src/math.o $(BUILD_DIR)/src/mosaic/hook.o $(BUILD_DIR)/src/cx4/hook.o $(BUILD_DIR)/src/sub_screen.o: src/upper/bridge.inc src/cx4/memory.h
$(BUILD_DIR)/src/upper/%.o $(BUILD_DIR)/src/math/%.o: src/upper/jobs.h Makefile
$(BUILD_DIR)/src/upper/%.o: src/upper/%.c
	$(COMPILE_UPPER)
$(BUILD_DIR)/src/math/%.o: src/math/%.c
	$(COMPILE_UPPER)
$(BUILD_DIR)/src/mosaic/mode7.o: src/mosaic/mode7.c src/upper/jobs.h Makefile
	$(COMPILE_UPPER)
# The second lab build runs the interpreter too and compares
$(BUILD_DIR)/src/cx4/%.o: UPPER_FLAGS += $(if $(filter 2,$(LAB)),-DCX4_COMPARE -DCX4_RUN=cx4_run_both,-DCX4_RUN=cx4_run_fast)
$(BUILD_DIR)/src/cx4/%.o: src/cx4/%.c src/cx4/memory.h src/cx4/cx4.h src/cx4/table.inc src/upper/jobs.h Makefile
	$(COMPILE_UPPER)

%.elf: $(N64_LIBDIR)/n64.ld
	@mkdir -p $(dir $@)
	@echo "    [LD] $@"
	$(CXX) -o $@ $(filter-out $(N64_LIBDIR)/n64.ld,$^) -lc $(patsubst %,-Wl$(COMMA)%,$(LDFLAGS)) -Wl,-Map=$(BUILD_DIR)/$(notdir $(basename $@)).map
	$(N64_SIZE) -G $@

.SILENT:

all: $(PROJ_NAME).z64

$(BUILD_DIR)/$(PROJ_NAME).elf: $(OFILES)

$(OFILES): $(HFILES)

# src/zzz_dsp1_read_pair.S returns into the middle of these two and relies on their first six words
WORD_READ := 92020000 22b5fff0 00403025 92020001 00021200 00461025
$(PROJ_NAME).z64: | $(BUILD_DIR)/word_reads.ok
$(BUILD_DIR)/word_reads.ok: $(BUILD_DIR)/$(PROJ_NAME).elf
	for f in cpu_lda16 cpu_bit16m; do \
		found=$$($(N64_OBJDUMP) -d $< | grep -A6 "<$$f>:$$" | awk 'NR > 1 {print $$2}' | xargs); \
		if [ "$$found" != "$(WORD_READ)" ]; then \
			echo "error: $$f begins with $$found, src/zzz_dsp1_read_pair.S needs $(WORD_READ)"; exit 1; \
		fi; \
	done
	touch $@

# Tells the tools where the block is: address and size with 8 MB, then with 4 MB
$(BUILD_DIR)/lab.dfs: src/lab_block.inc
	@mkdir -p $(dir $@)
	printf 'N64ELAB1\200\174\0\0\0\004\0\0\200\077\200\0\0\0\200\0' > $@

clean:
	rm -rf $(BUILD_DIR) $(PROJ_NAME).z64

.PHONY: all clean
