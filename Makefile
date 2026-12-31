.DEFAULT_GOAL := help
.PHONY: help app controls test test-portable

help:
	@printf '%s\n' \
	  'GlowLogoStudio development commands:' \
	  '  make app            Package the menu-only variant (-MenuBar.app, macOS SDK 26+).' \
	  '  make controls       Package the full app (standard .app name, full Xcode 26+).' \
	  '  make test           Run portable checks and Swift tests (macOS).' \
	  '  make test-portable  Run Python integration and packaging checks (macOS/Linux).' \
	  '' \
	  'Outputs go to build/. Existing .app bundles are never overwritten.' \
	  'See VERSION and BUILD_NUMBER; override values or STUDIO_APP_PATH when needed.'

app:
	sh scripts/build-studio.sh

controls:
	sh scripts/build-studio-controls.sh

test-portable:
	sh scripts/test-portable.sh

test: test-portable
	@if [ "$$(uname -s)" != Darwin ]; then \
	  echo 'Swift hardware/UI tests require macOS; portable checks completed.' >&2; exit 2; \
	fi
	xcrun swift run LogoLightTests
