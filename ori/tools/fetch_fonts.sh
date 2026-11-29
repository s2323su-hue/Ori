#!/usr/bin/env bash
# Downloads the fonts Ori uses into ori/qml/fonts (they're not stored in git).
FONTS="$(cd "$(dirname "$0")/../qml" && pwd)/fonts"
mkdir -p "$FONTS"
get() { [ -s "$FONTS/$1" ] && return; curl -fsSL -o "$FONTS/$1" "$2" && echo "  got $1" || { rm -f "$FONTS/$1"; echo "  couldn't download $1"; }; }
get Fredoka-Bold.ttf            "https://cdn.jsdelivr.net/fontsource/fonts/fredoka@latest/latin-700-normal.ttf"
get Fredoka-SemiBold.ttf        "https://cdn.jsdelivr.net/fontsource/fonts/fredoka@latest/latin-600-normal.ttf"
get Anton-Regular.ttf           "https://cdn.jsdelivr.net/fontsource/fonts/anton@latest/latin-400-normal.ttf"
get Arimo-Regular.ttf           "https://cdn.jsdelivr.net/fontsource/fonts/arimo@latest/latin-400-normal.ttf"
get Nunito-Black.ttf            "https://cdn.jsdelivr.net/fontsource/fonts/nunito@latest/latin-900-normal.ttf"
get Nunito-Variable.ttf         "https://github.com/google/fonts/raw/main/ofl/nunito/Nunito%5Bwght%5D.ttf"
get Inter-Variable.ttf          "https://github.com/google/fonts/raw/main/ofl/inter/Inter%5Bopsz%2Cwght%5D.ttf"
get InstrumentSerif-Italic.ttf  "https://github.com/google/fonts/raw/main/ofl/instrumentserif/InstrumentSerif-Italic.ttf"
get InstrumentSerif-Regular.ttf "https://github.com/google/fonts/raw/main/ofl/instrumentserif/InstrumentSerif-Regular.ttf"
