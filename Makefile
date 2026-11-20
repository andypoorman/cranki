SDK ?= $(shell cat ~/.Playdate/config 2>/dev/null | awk '/SDKRoot/ {print $$2}')
SDK := $(or $(PLAYDATE_SDK_PATH),$(SDK),$(HOME)/Developer/PlaydateSDK)
PDC = $(SDK)/bin/pdc
SIM = $(SDK)/bin/Playdate\ Simulator.app/Contents/MacOS/Playdate\ Simulator
PDX = build/Cranki.pdx
FONTS = Roobert-11-Medium Roobert-20-Medium Roobert-24-Medium

.PHONY: all build run test fonts clean device shots

all: build

fonts:
	@mkdir -p source/fonts
	@for f in $(FONTS); do \
		cp -n "$(SDK)/Resources/Fonts/Roobert/$$f.fnt" source/fonts/ 2>/dev/null || true; \
		cp -n "$(SDK)/Resources/Fonts/Roobert/$$f-table-"*.png source/fonts/ 2>/dev/null || true; \
	done

build: fonts
	@mkdir -p build
	"$(PDC)" -sdkpath "$(SDK)" source $(PDX)

run: build
	open -a "$(SDK)/bin/Playdate Simulator.app" $(PDX)

# Install to a Playdate connected over USB (needs pdutil from the SDK).
device: build
	"$(SDK)/bin/pdutil" install $(PDX)

# Run the Simulator through each scene and save screenshots to build/shots.
DATA = $(SDK)/Disk/Data/com.andypoorman.cranki
shots: build
	@mkdir -p build/shots "$(DATA)"
	@printf '%s\n' "$(CURDIR)/build/shots" > "$(DATA)/devshots"
	@"$(SDK)/bin/Playdate Simulator.app/Contents/MacOS/Playdate Simulator" "$(CURDIR)/$(PDX)" & \
		pid=$$!; sleep 8; kill $$pid; rm -f "$(DATA)/devshots"
	@ls build/shots

test:
	@if command -v lua >/dev/null; then lua tests/run.lua; \
	else uv run --with lupa python tests/run_lupa.py; fi

clean:
	rm -rf build
