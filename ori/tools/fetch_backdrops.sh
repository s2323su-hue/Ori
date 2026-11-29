#!/usr/bin/env bash
# Downloads a starter set of real photos for the Stage / Collage lyric backdrops.
# Photos from Pexels (free to use, no attribution required by the Pexels licence).
# You can add your own: put any .jpg/.png in ~/.local/share/ori/backdrops/
#   cassette-*.jpg  -> used for "Cassette"
#   mic-*.jpg       -> used for "Mic"
#   anything else   -> used for "My photos"
DIR="$HOME/.local/share/ori/backdrops"
mkdir -p "$DIR"
get() { [ -s "$DIR/$1" ] && return; curl -fsSL -o "$DIR/$1" "$2" && echo "  got $1" || { rm -f "$DIR/$1"; echo "  couldn't download $1"; }; }
Q="?auto=compress&cs=tinysrgb&w=1600"
get cassette-1.jpg "https://images.pexels.com/photos/3642351/pexels-photo-3642351.jpeg$Q"
get cassette-2.jpg "https://images.pexels.com/photos/4296351/pexels-photo-4296351.jpeg$Q"
get mic-1.jpg      "https://images.pexels.com/photos/10854610/pexels-photo-10854610.jpeg$Q"
get mic-2.jpg      "https://images.pexels.com/photos/2918998/pexels-photo-2918998.jpeg$Q"
echo "Backdrops are in $DIR. Restart Ori to pick up new ones: systemctl --user restart ori-ui"
