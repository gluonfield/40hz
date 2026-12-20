#!/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p FortyHz.app/Contents/MacOS
swiftc -parse-as-library -O -framework AppKit -framework Metal -framework MetalKit -framework AVFoundation -framework CoreGraphics -o FortyHz.app/Contents/MacOS/FortyHz Stimulus.swift AppMain.swift
cp Info.plist FortyHz.app/Contents/Info.plist
codesign --force --sign - FortyHz.app
