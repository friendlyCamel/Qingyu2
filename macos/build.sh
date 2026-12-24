#!/bin/zsh
set -eu
cd "$(dirname "$0")"
export PATH="/Library/TeX/texbin:$PATH"
mkdir -p build/{tmp,cache,figure}
export TMPDIR="$PWD/build/tmp"
APP="$PWD/build/晴雨貳号.app"
RES="$APP/Contents/Resources"
mkdir -p "$RES" "$APP/Contents/MacOS"
swift -module-cache-path "$PWD/build/cache" icon.swift "$PWD/build/Qingyu2.iconset"
iconutil -c icns -o build/Qingyu2.icns build/Qingyu2.iconset
(cd build/figure && xelatex -no-shell-escape -halt-on-error -interaction=batchmode ../../src/wave.tex)
cp build/Qingyu2.icns build/figure/wave.pdf src/{blank.tex,example.tex,terms.txt,guide.txt} ../LICENSE ../mcp/tools.json "$RES/"
cp src/Info.plist "$APP/Contents/"
swiftc -swift-version 5 -target arm64-apple-macos13.0 -module-cache-path "$PWD/build/cache" \
    -framework PDFKit -framework AppKit -framework UniformTypeIdentifiers src/*.swift -o "$APP/Contents/MacOS/Qingyu2"
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"
if [[ "$#" -gt 0 && "$1" == "--test" ]]; then
    shift
    "$APP/Contents/MacOS/Qingyu2" --selftest "$@"
fi
python3 package.py
echo "$APP"
