SHELL := /bin/bash
export MACOSX_DEPLOYMENT_TARGET = 14.0
APP := build/bundle
CORE := Sources/Pairing.swift Sources/Role.swift Sources/Discovery.swift Sources/Transport.swift Sources/Frames.swift Sources/ScreenTiles.swift Sources/Input.swift
.PHONY: all test clean
all: build/app.stamp

build/Tiles.o: Sources/Tiles.c Sources/Tiles.h Makefile
	@mkdir -p build
	clang -target arm64-apple-macos14.0 -Wall -Wextra -O3 -c $< -o $@

build/app.stamp: build/Tiles.o Sources/* Info.plist Makefile Icon.swift
	@mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources"
	clang -target arm64-apple-macos14.0 -O2 -fobjc-arc -c Sources/Virtual.m -o build/Virtual.o
	swiftc -target arm64-apple-macos14.0 -swift-version 5 -whole-module-optimization -O -import-objc-header Sources/Virtual.h Sources/*.swift build/Virtual.o build/Tiles.o -o "$(APP)/Contents/MacOS/DirectScreenSharing"
	cp Info.plist "$(APP)/Contents/"
	swift Icon.swift
	iconutil -c icns build/App.iconset -o "$(APP)/Contents/Resources/App.icns"
	@tmp=$$(mktemp -d); trap 'rm -rf "$$tmp"' EXIT; \
	ditto "$(APP)" "$$tmp/Direct Screen Sharing.app" && \
	codesign --force --sign - "$$tmp/Direct Screen Sharing.app" && \
	ditto "$$tmp/Direct Screen Sharing.app" "build/Direct Screen Sharing.app"
	codesign --verify "build/Direct Screen Sharing.app"
	@touch $@

test: build/Tests
	build/Tests

build/Tests: build/Tiles.o $(CORE) Tests/*.swift
	@mkdir -p build
	swiftc -target arm64-apple-macos14.0 -swift-version 5 -whole-module-optimization -O -import-objc-header Sources/Tiles.h $(CORE) build/Tiles.o Tests/*.swift -o $@

clean:
	rm -rf build

.PHONY: benchmark
benchmark: build/Drag
	build/Drag

build/Drag: build/Tiles.o $(CORE) Benchmarks/Drag.swift
	swiftc -target arm64-apple-macos14.0 -swift-version 5 -whole-module-optimization -O -import-objc-header Sources/Tiles.h $(CORE) build/Tiles.o Benchmarks/Drag.swift -o $@
