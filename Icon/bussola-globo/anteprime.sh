#!/bin/bash
# Uso: anteprime.sh <cartella di uscita>. Rende le anteprime con il motore di Icon Composer.
cd "$(dirname "$0")"; O="$1"; mkdir -p "$O"
T="/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool"
r() { "$T" "$PWD/Bussola.icon" --export-image --output-file "$O/$1.png" --platform macOS --rendition "$2" --width "$3" --height "$3" --scale 1 "${@:4}" >/dev/null || echo "errore: $1"; }
r chiara Default 1024
r scura Dark 1024
r trasparente ClearLight 1024
r colorata TintedDark 1024 --tint-color 0.85 --tint-strength 0.75
for s in 16 32 128; do r "misura-$s" Default $s; done
