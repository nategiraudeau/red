.PHONY: build run test test-native diagnose
build:
	./scripts/build.sh
run: build
	open dist/Red.app
test: test-native
	bun run --cwd frontend test
	bun run --cwd overlay test
diagnose: build
	./dist/Red.app/Contents/MacOS/Red --diagnose
test-native: test-settings test-runtime test-backdrop test-sweep
	mkdir -p .cache
	clang -O2 -ffp-contract=off -fobjc-arc -Wno-deprecated-declarations -framework Cocoa -framework Carbon -framework CoreGraphics -framework CoreImage -framework WebKit -framework QuartzCore tests/display_transition.m -o .cache/display-transition-test
	.cache/display-transition-test

.PHONY: test-settings test-runtime
test-settings:
	mkdir -p .cache
	clang -O2 -ffp-contract=off -fobjc-arc -Wall -Wextra -framework Foundation tests/settings.m cmd/red/settings.m -o .cache/settings-test
	.cache/settings-test
test-runtime:
	mkdir -p .cache
	clang -O2 -ffp-contract=off -fobjc-arc -Wall -Wextra -framework Foundation tests/runtime.m cmd/red/runtime.m -o .cache/runtime-test
	.cache/runtime-test

.PHONY: test-overlay
test-overlay:
	bun run --cwd overlay build
	mkdir -p .cache
	clang -O2 -ffp-contract=off -fobjc-arc -framework Cocoa -framework WebKit tests/overlay_webview.m -o .cache/overlay-webview-test
	bun build tests/overlay_pixels.ts --target browser --outfile .cache/overlay-pixels.js
	.cache/overlay-webview-test "$(CURDIR)/overlay/dist/index.html" "$(CURDIR)/.cache/overlay-pixels.js"

.PHONY: test-backdrop
test-backdrop:
	mkdir -p .cache
	clang -O2 -ffp-contract=off -fobjc-arc -Wall -Wextra -Wno-unused-parameter -framework Cocoa -framework QuartzCore tests/backdrop_filter.m -o .cache/backdrop-filter-test
	.cache/backdrop-filter-test

.PHONY: test-sweep
test-sweep:
	mkdir -p .cache
	clang -O2 -ffp-contract=off -fobjc-arc -Wno-deprecated-declarations -framework Cocoa -framework CoreGraphics -framework WebKit -framework QuartzCore tests/sweep_controller.m -o .cache/sweep-controller-test
	.cache/sweep-controller-test
