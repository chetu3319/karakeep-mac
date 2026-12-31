#!/bin/zsh
# Prints the sections the app finds in the PDFs named, to compare with the papers. It sends nothing anywhere. Run it from `apple`.
# With --without-outline, it goes by the headings even where a file has an outline.
set -e
out=$(mktemp -d); trap 'rm -rf $out' EXIT
flags=(-O -swift-version 6 -suppress-warnings)
xcrun swiftc $flags -parse-as-library -emit-library -static -emit-module -module-name KarakeepKit \
    -emit-module-path $out/KarakeepKit.swiftmodule -o $out/libKarakeepKit.a KarakeepKit/Sources/**/*.swift
xcrun swiftc $flags -parse-as-library -I $out -L $out -lKarakeepKit -o $out/show Karakeep/{PDFOutlineReader,PDFLines}.swift scripts/contents-sections.swift
$out/show "$@"
