#!/usr/bin/env bash
# Downloads a starter set of real photos for the Stage / Collage lyric backdrops:
# a single cassette or microphone on a plain background, so the object stands out.
# Photos from Unsplash (free to use under the Unsplash licence).
# You can add your own: put any .jpg/.png in ~/.local/share/ori/backdrops/
#   cassette-*.jpg  -> used for "Cassette"
#   mic-*.jpg       -> used for "Mic"
#   anything else   -> used for "My photos"
DIR="$HOME/.local/share/ori/backdrops"
mkdir -p "$DIR"
# the first, busier set (replaced by these)
rm -f "$DIR"/cassette-1.jpg "$DIR"/cassette-2.jpg "$DIR"/mic-1.jpg "$DIR"/mic-2.jpg
get() { [ -s "$DIR/$1" ] && return; curl -fsSL -o "$DIR/$1" "https://images.unsplash.com/$2?w=1600&q=80&fm=jpg" && echo "  got $1" || { rm -f "$DIR/$1"; echo "  couldn't download $1"; }; }
get cassette-tdk.jpg    photo-1644365978029-d14ed81d8aa5   # black TDK cassette on white (Etienne Girardet)
get cassette-white.jpg  photo-1565656898731-61d5df85f9a7   # white cassette (Daniel Schludi)
get cassette-bw.jpg     photo-1589128995173-e1cd084b3db9   # black and white cassette (Gregory Wong)
get mic-studio.jpg      photo-1567255418477-42066df75420   # studio microphone, greyscale (Clo Art)
get mic-black.jpg       photo-1590602846581-7d3eec520d07   # black microphone on white (Jukka Aalho)
get mic-grey.jpg        photo-1620245446020-879dc5cf2414   # black and grey microphone on white (Jon Tyson)
echo "Backdrops are in $DIR. Restart Ori to pick up new ones: systemctl --user restart ori-ui"
