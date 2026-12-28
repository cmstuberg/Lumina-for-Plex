# Shared PowerPC build rules: one fat Mach-O with a slice per CPU family.
#
#   g3 -> ppc750   (-mcpu=G3, no AltiVec)   runs on G3, G4, G5
#   g4 -> ppc7400  (-mcpu=G4, -maltivec)    runs on G4, G5
#   g5 -> ppc970   (-mcpu=G5, -maltivec)    runs on G5
#
# dyld (10.4 and 10.5) picks the best slice for the CPU it's running on, so a single
# binary gets AltiVec on G4/G5 and still runs on a G3. All slices target 10.4.
#
# A project Makefile sets PRODUCT (and/or LIBRARY) and SRCS (plus optional
# CFLAGS/LDFLAGS/CPUS), then includes this file. It gets build/$(PRODUCT), a lipo'd
# binary, and/or build/$(LIBRARY), a lipo'd static library. Before
# merging, tools/check-slices scans the project's own g3 objects for AltiVec
# (libraries are scanned when they're built), then checks the fat binary's slices. Code can use PPC_SLICE ("g3"/"g4"/"g5") and __VEC__.
#
#   make CPUS="g4 g5"   # drop the G3 slice when a project can't support it
#   make CPUS=g5        # quick single-slice build while iterating

#
# Two build profiles:
#
#   PROFILE=tiger    (default) Apple gcc-4.0, MacOSX10.4u.sdk, 10.4, g3 g4 g5, into build/
#   PROFILE=leopard  MacPorts gcc-mp-15 (GCC 15), MacOSX10.5.sdk, 10.5, g4 g5 only (Leopard
#                    needs a G4), into build-leopard/. libgcc is linked statically so the
#                    binary needs nothing from /opt/local.
#
#   make PROFILE=leopard

TOP      := $(dir $(lastword $(MAKEFILE_LIST)))..
PROFILE  ?= tiger
OPT      ?= -O2
WARN     ?= -Wall -Wextra -Wno-unused-parameter

ifeq ($(PROFILE),leopard)
CPUS     ?= g4 g5
SDK      ?= /Developer/SDKs/MacOSX10.5.sdk
MIN_OS   ?= 10.5
CC       := /opt/local/bin/gcc-mp-15
B        := build-leopard
PROFILE_LDFLAGS := -static-libgcc
# FSF GCC has no -arch for CPU subtypes; -mcpu alone marks the slice ppc7400 / ppc970.
# -mno-powerpc64: FSF GCC's -mcpu=970 otherwise uses 64-bit registers in 32-bit
# code (_ARCH_PPC64), which Apple's GCC never did; OpenSSL crashed with it.
CPUFLAGS_g4 := -mcpu=7400 -mtune=7400 -maltivec -DPPC_SLICE='"g4"'
CPUFLAGS_g5 := -mcpu=970  -mtune=970  -maltivec -mno-powerpc64 -DPPC_SLICE='"g5"'
else ifeq ($(PROFILE),tiger)
CPUS     ?= g3 g4 g5
SDK      ?= /Developer/SDKs/MacOSX10.4u.sdk
MIN_OS   ?= 10.4
CC       := /usr/bin/gcc-4.0
B        := build
PROFILE_LDFLAGS :=
CPUFLAGS_g3 := -arch ppc     -mcpu=G3 -mtune=G3           -DPPC_SLICE='"g3"'
CPUFLAGS_g4 := -arch ppc7400 -mcpu=G4 -mtune=G4 -maltivec -DPPC_SLICE='"g4"'
CPUFLAGS_g5 := -arch ppc970  -mcpu=G5 -mtune=G5 -maltivec -DPPC_SLICE='"g5"'
else
$(error PROFILE must be tiger or leopard)
endif
COMMON   := -isysroot $(SDK) -mmacosx-version-min=$(MIN_OS)

OBJNAMES := $(addsuffix .o,$(basename $(SRCS)))

define ppc_slice
$$(B)/$(1)/%.o: %.m
	@mkdir -p $$(@D)
	$$(CC) $$(COMMON) $$(CPUFLAGS_$(1)) $$(OPT) $$(WARN) $$(CFLAGS) -c -o $$@ $$<
$$(B)/$(1)/%.o: %.c
	@mkdir -p $$(@D)
	$$(CC) $$(COMMON) $$(CPUFLAGS_$(1)) $$(OPT) $$(WARN) $$(CFLAGS) -c -o $$@ $$<
ifneq ($(PRODUCT),)
$$(B)/$(1)/$$(PRODUCT): $$(addprefix $$(B)/$(1)/,$$(OBJNAMES))
	$$(CC) $$(COMMON) $$(CPUFLAGS_$(1)) -o $$@ $$^ $$(PROFILE_LDFLAGS) $$(LDFLAGS)
endif
ifneq ($(LIBRARY),)
$$(B)/$(1)/$$(LIBRARY): $$(addprefix $$(B)/$(1)/,$$(OBJNAMES))
	rm -f $$@
	ar rc $$@ $$^
	ranlib $$@
endif
endef
$(foreach c,$(CPUS),$(eval $(call ppc_slice,$(c))))

ifneq ($(PRODUCT),)
$(B)/$(PRODUCT): $(foreach c,$(CPUS),$(B)/$(c)/$(PRODUCT))
	$(if $(filter g3,$(CPUS)),$(TOP)/tools/check-slices $(addprefix $(B)/g3/,$(OBJNAMES)))
	lipo -create $^ -output $@
	$(TOP)/tools/check-slices $@
endif

# A static library instead of (or as well as) an executable: set LIBRARY := libfoo.a.
# Each slice is archived (and ranlib'd) thin, then merged. Never ranlib the fat
# archive: Leopard's ranlib keeps only one slice.
ifneq ($(LIBRARY),)
$(B)/$(LIBRARY): $(foreach c,$(CPUS),$(B)/$(c)/$(LIBRARY))
	lipo -create $^ -output $@
	$(TOP)/tools/check-slices $@
endif
