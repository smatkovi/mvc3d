#!/bin/bash
# Baut edge264 und ein FFmpeg mit MVC-3D-Unterstützung (libedge264-Decoder + mpegts-Option merge_mvc)
# nach ./prefix. Das System-FFmpeg bleibt unangetastet; mvcplay.sh verwendet ./prefix automatisch.
#
# Damit mpv die Bibliotheken nutzen kann, muss die Hauptversion von libavcodec zu der passen,
# gegen die mpv gebaut ist (siehe `mpv -v --version`). FFMPEG_BASE wählt den FFmpeg-Commit.
set -euo pipefail
dir=$(dirname "$(readlink -f "$0")")
cd "$dir"
prefix="$dir/prefix"
base=$(cat patches/FFMPEG_BASE)
jobs=$(nproc)

echo "== edge264"
git submodule update --init edge264
make -C edge264 -j"$jobs"
make -C edge264 install PREFIX="$prefix"

echo "== FFmpeg $base"
if [[ ! -d ffmpeg/.git ]]; then
  git init -q ffmpeg
  git -C ffmpeg remote add origin https://git.ffmpeg.org/ffmpeg.git
fi
if ! git -C ffmpeg cat-file -e "$base^{commit}" 2>/dev/null; then
  git -C ffmpeg fetch --depth 1 origin "$base"
fi
if git -C ffmpeg apply --check --reverse ../patches/ffmpeg-mvc.patch 2>/dev/null; then
  echo "Patch ist bereits angewendet."
else
  git -C ffmpeg checkout -q -f "$base"
  git -C ffmpeg apply ../patches/ffmpeg-mvc.patch
fi

cd ffmpeg
PKG_CONFIG_PATH="$prefix/lib/pkgconfig" ./configure \
  --prefix="$prefix" --enable-gpl --enable-shared --disable-static --disable-doc \
  --enable-libedge264 --extra-ldflags="-Wl,-rpath,$prefix/lib"
make -j"$jobs"
make install
echo
echo "Fertig. Test:  $prefix/bin/ffmpeg -hide_banner -decoders | grep edge264"
