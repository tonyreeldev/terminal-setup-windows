#!/bin/bash
# Compila "Oh My Posh Setup.app" (universal: Intel + Apple Silicon).
# Requiere solo las Command Line Tools de Xcode (xcode-select --install).
set -euo pipefail

cd "$(dirname "$0")"
APP="Oh My Posh Setup.app"
BIN="OhMyPoshSetup"
BUILD="$(mktemp -d)"
trap 'rm -rf "$BUILD"' EXIT

PIDS=()
for arch in x86_64 arm64; do      # las dos arquitecturas a la vez
    echo "▶ Compilando ${arch}…"
    swiftc -O -wmo -swift-version 5 -parse-as-library \
        -target "$arch-apple-macos13.0" \
        Sources/*.swift -o "$BUILD/$BIN-$arch" &
    PIDS+=($!)
done
for pid in "${PIDS[@]}"; do wait "$pid"; done

# Icono: se regenera si no existe o si cambió su código
if [[ ! -f AppIcon.icns || Tools/MakeIcon.swift -nt AppIcon.icns ]]; then
    echo "▶ Generando icono…"
    swiftc Tools/MakeIcon.swift -o "$BUILD/makeicon"
    "$BUILD/makeicon" "$BUILD/icon-1024.png" >/dev/null
    ICONSET="$BUILD/AppIcon.iconset"
    mkdir -p "$ICONSET"
    for s in 16 32 128 256 512; do
        sips -z $s $s "$BUILD/icon-1024.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
        sips -z $((s * 2)) $((s * 2)) "$BUILD/icon-1024.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
    done
    iconutil -c icns "$ICONSET" -o AppIcon.icns
    cp "$BUILD/icon-1024.png" AppIcon.png
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create "$BUILD/$BIN-x86_64" "$BUILD/$BIN-arm64" -output "$APP/Contents/MacOS/$BIN"
cp Info.plist "$APP/Contents/Info.plist"
[[ -f AppIcon.icns ]] && cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# Copia del catálogo de esquemas de color de WezTerm, para usarlo sin conexión
cp Resources/colorschemes.json "$APP/Contents/Resources/colorschemes.json"

codesign --force --deep --sign - "$APP"
echo "✔ Listo: $(pwd)/$APP"
