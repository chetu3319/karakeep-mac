#!/bin/zsh
# Prints the sections the app finds in the PDFs named, to compare with the papers. It sends nothing anywhere. Run it from `apple`.
# With --lines first, it asks Gemini for a line on each: see contents-try.swift, as that sends the papers' text.
# With --without-outline, it goes by the headings even where a file has an outline.
set -e
out=$(mktemp -d); trap 'rm -rf $out' EXIT
main=contents-sections
[[ $1 == --lines ]] && main=contents-try
flags=(-O -swift-version 6 -suppress-warnings)
xcrun swiftc $flags -parse-as-library -emit-library -static -emit-module -module-name KarakeepKit \
    -emit-module-path $out/KarakeepKit.swiftmodule -o $out/libKarakeepKit.a KarakeepKit/Sources/**/*.swift
xcrun swiftc $flags -parse-as-library -I $out -L $out -lKarakeepKit -o $out/show Karakeep/{PDFOutlineReader,PDFLines}.swift scripts/$main.swift
$out/show "$@"
