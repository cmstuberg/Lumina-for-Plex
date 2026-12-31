# Lumina (the Star build): G4/G5, Mac OS X 10.5.
#
#   make              # build/Lumina.app (make -C ../PlexKit first)
#   make run          # through tools/gui-run on the quad
#
# Slice 1: full screen, the splash, Plex sign-in. Lumina's code is its own copy of
# Sonora's (see ../COPIED-FROM-SONORA.md); nothing is shared with Sonora at build time.
PRODUCT := Lumina
SRCS    := main.m LMAppController.m LMHomeView.m LMSidebar.m LMChoiceView.m LMSearchView.m LMSettingsView.m LMPhotoView.m LMUserView.m LMScreenSaverView.m LMGridView.m LMDetailView.m LMPlayer.m LMEngine.c LMYUV.c LMDraw.m LMInput.m LMSession.m LMArt.m LMLibrary.m LMPlayback.m LMGPU.m LMTextEntryView.m LMTogether.m LMNotice.m LMDesk.m LMDeskStyle.m LMDeskNav.m LMDeskHome.m LMDeskMenu.m LMDeskGrid.m LMDeskDetail.m LMDeskSearch.m LMDeskSettings.m LMDeskChoice.m LMDeskEntry.m LMDeskUser.m LMDeskPhoto.m qrcodegen.c
CPUS    := g4 g5
SDK     := /Developer/SDKs/MacOSX10.5.sdk
MIN_OS  := 10.5
SPARKLE_FW := ../../sparkle/build/Sparkle.framework
GROWL_FW   := ../../growl/build/Growl.framework
CFLAGS  := -std=gnu99 -I../Shared -I../PlexKit/src -fobjc-exceptions -F../../sparkle/build -F../../growl/build
BUNDLE  := build/Lumina.app
vpath %.m ../Shared
vpath %.c ../Shared

all: $(BUNDLE)

include ../../mk/ppc.mk
include ../../mk/tls.mk
include ../../mk/json.mk

# our ffmpeg, the video build (av: PROFILE=video ./build.sh), shipped as replaceable LGPL dylibs
AVV     := ../../av/dist-video
AVV_DYLIBS = $(wildcard $(AVV)/Frameworks/*.[0-9]*.dylib)
CFLAGS  += -I$(AVV)/include
LDFLAGS += ../PlexKit/build/libplexkit.a \
           $(addprefix $(AVV)/Frameworks/,libavformat.dylib libavcodec.dylib libswresample.dylib libavutil.dylib) \
           -framework Cocoa -framework Carbon -framework IOKit -framework QuartzCore -framework CoreServices -framework Security \
           -framework OpenGL -framework AudioUnit -framework CoreAudio -framework ApplicationServices \
           -F../../sparkle/build -framework Sparkle -F../../growl/build -framework Growl

$(foreach c,$(CPUS),$(addprefix build/$(c)/,$(OBJNAMES))): $(wildcard *.h ../Shared/*.h ../PlexKit/src/*.h)
$(foreach c,$(CPUS),build/$(c)/$(PRODUCT)): ../PlexKit/build/libplexkit.a | $(SPARKLE_FW) $(GROWL_FW)
$(SPARKLE_FW):
	$(MAKE) -C ../../sparkle
$(GROWL_FW):
	$(MAKE) -C ../../growl

LICENSES := ../../tls/src/openssl-*/LICENSE.txt:OpenSSL.txt ../../tls/src/curl-*/COPYING:curl.txt \
            ../../tls/src/zlib-*/LICENSE:zlib.txt $(JSONC_LICENSE):json-c.txt \
            ../../sparkle/src/Sparkle-*/License.txt:Sparkle.txt $(GROWL_FW)/Versions/A/Resources/License.txt:Growl.txt \
            ../Shared/qrcodegen-LICENSE.txt:qrcodegen.txt
$(BUNDLE): build/$(PRODUCT) Info.plist ../art/Lumina.icns ../art/splash.jpg
	rm -rf build/Lumina.app
	mkdir -p $@/Contents/MacOS $@/Contents/Resources/Licenses
	cp Info.plist $@/Contents/Info.plist
	printf "APPLLumn" > $@/Contents/PkgInfo
	cp build/$(PRODUCT) $@/Contents/MacOS/Lumina
	strip -S $@/Contents/MacOS/Lumina      # names kept: hang samples and crash logs read
	cp ../art/Lumina.icns $@/Contents/Resources/
	cp ../art/splash.jpg $@/Contents/Resources/splash.jpg
	cp $(TLS_CACERT) $@/Contents/Resources/cacert.pem
	mkdir -p $@/Contents/Frameworks
	cp $(AVV_DYLIBS) $@/Contents/Frameworks/
	cp -R $(SPARKLE_FW) $(GROWL_FW) $@/Contents/Frameworks/
	cp $(AVV)/share/licenses/ffmpeg-COPYING.LGPLv2.1 "$@/Contents/Resources/Licenses/ffmpeg (LGPL 2.1).txt"
	set -e; for l in $(LICENSES); do cp $${l%%:*} "$@/Contents/Resources/Licenses/$${l##*:}"; done
	cp $(TOP)/LICENSE $@/Contents/Resources/Licenses/Lumina.txt
	$(TOP)/tools/check-slices $@/Contents/MacOS/Lumina $@/Contents/Frameworks/Sparkle.framework/Versions/A/Sparkle $@/Contents/Frameworks/Growl.framework/Versions/A/Growl
	@du -sh $@

# the art: the icon from the master without the floor shadow; the splash scaled to 1920 wide
../art/Lumina.icns: ../art/icon-master.png
	$(TOP)/tools/make-icns.sh $< $@
../art/splash.jpg: ../art/splash-original.jpg
	sips -Z 1920 -s formatOptions 90 $< --out $@ > /dev/null

VERSION := $(shell /usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Info.plist)
dist: $(BUNDLE)
	rm -f build/Lumina-$(VERSION).zip
	cd build && ditto -c -k --keepParent Lumina.app Lumina-$(VERSION).zip

run: $(BUNDLE)
	$(TOP)/tools/gui-run -t 60 $(CURDIR)/$(BUNDLE)/Contents/MacOS/Lumina

clean:
	rm -rf build/g4 build/g5 build/Lumina build/Lumina.app
.PHONY: all run clean dist
