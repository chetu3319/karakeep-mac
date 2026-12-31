#!/bin/zsh
# The iPad's PDF view on this Mac's own UIKit and PDFKit (Mac Catalyst), which can be newer than any simulator's. It asks the view
# all that UIKit asks when a finger comes down, and checks which taps are ours. Run it from `apple`, with macOS 27 or later.
set -e
out=$(mktemp -d); trap 'rm -rf $out' EXIT
sdk=$(xcrun --sdk macosx --show-sdk-path)
flags=(-target arm64-apple-ios26.0-macabi -sdk $sdk -Fsystem $sdk/System/iOSSupport/System/Library/Frameworks -swift-version 6 -D DEBUG -suppress-warnings)
xcrun swiftc $flags -parse-as-library -emit-library -static -emit-module -module-name KarakeepKit \
    -emit-module-path $out/KarakeepKit.swiftmodule -o $out/libKarakeepKit.a KarakeepKit/Sources/**/*.swift
sed 's/^@main$//' Karakeep/KarakeepApp.swift > $out/KarakeepApp.swift
xcrun swiftc $flags -module-name Karakeep -I $out -L $out -lKarakeepKit -o $out/check \
    ${(f)"$(ls Karakeep/*.swift | grep -v KarakeepApp.swift)"} $out/KarakeepApp.swift scripts/touch-pdf-check/main.swift
$out/check
