#!/bin/bash
# Spielt Blu-ray-3D-Video (H.264 MVC) in 3D mit mpv ab.
# Aufruf: mvcplay.sh <eingabe> [modus] [weitere mpv-Optionen]
#   eingabe:  BDMV/STREAM/SSIF/xxxxx.ssif   beide Ansichten in einer Datei – bevorzugt:
#                                           mit Ton, Untertiteln und Spulen (gepatchtes FFmpeg, siehe build-ffmpeg.sh)
#             basis.m2ts zusatz.m2ts        zwei getrennte Dateien – nur Bild, ohne Spulen
#             mvc.264                       mit mvcmerge.py zusammengeführt – nur Bild, ohne Spulen
# Ohne gepatchtes FFmpeg (oder mit MVC_PIPE=1) wird auch die .ssif über die Pipe abgespielt.
#
# Modi:
#   sbs       nebeneinander, volle Auflösung (3840x1080)   – Beamer/Monitor mit SBS-Eingang (Full-SBS)
#   sbs-half  nebeneinander, je Auge halbe Breite (1920x1080) – Standard „Side-by-Side“ an 3D-TVs/Beamern
#   tab       übereinander, volle Auflösung (1920x2160)
#   tab-half  übereinander, je Auge halbe Höhe (1920x1080)    – Standard „Top-and-Bottom“, ideal für Polfilter-Monitore
#   rows      zeilenweise verschachtelt (1920x1080)        – Polfilter-Monitore ohne eigenen 3D-Modus
#   anaglyph  Rot/Cyan (Dubois)                            – zum Testen ohne 3D-Hardware
#   left|right  nur ein Auge (2D)
#   Mit -swap im Namen (z. B. tab-half-swap) werden die Augen vertauscht, falls das 3D „umgestülpt“ wirkt.
set -euo pipefail
ins=()
while (( $# )) && [[ ${1,,} =~ \.(ssif|m2ts|mts|ts|264|h264)$ ]]; do ins+=("$1"); shift; done
(( ${#ins[@]} )) || { sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }
mode=${1:-tab-half}; (( $# )) && shift

swap=0; [[ $mode == *-swap ]] && { swap=1; mode=${mode%-swap}; }
# $IN wird unten ersetzt (sbsl bzw. sbsr bei -swap); Ausgabe immer mit quadratischen Pixeln
case $mode in
  sbs)      vf="stereo3d=IN:sbsl" ;;                                    # 3840x1080
  sbs-half) vf="stereo3d=IN:sbsl,scale=1920:1080" ;;                   # je Auge 960x1080
  tab)      vf="stereo3d=IN:abl" ;;                                     # 1920x2160
  tab-half) vf="stereo3d=IN:abl,scale=1920:1080" ;;                    # je Auge 1920x540
  rows)     vf="stereo3d=IN:abl,scale=1920:1080,stereo3d=ab2l:irl" ;;  # Zeilen abwechselnd L/R, 1920x1080
  anaglyph) vf="stereo3d=IN:arcd" ;;
  left)     vf="stereo3d=IN:ml" ;;
  right)    vf="stereo3d=IN:mr" ;;
  *) echo "Unbekannter Modus: $mode" >&2; exit 1 ;;
esac
inp=sbsl; (( swap )) && inp=sbsr
vf="${vf//IN/$inp},setsar=1"

dir=$(dirname "$(readlink -f "$0")")
lib="$dir/prefix/lib"
title="MVC 3D – $mode"

# Weg 1: gepatchtes FFmpeg (merge_mvc + libedge264) direkt in mpv
if (( ${#ins[@]} == 1 )) && [[ ${ins[0],,} =~ \.(ssif|m2ts|mts|ts)$ ]] && [[ -z ${MVC_PIPE:-} ]] \
   && [[ -e $lib/libavcodec.so ]]; then
  exec env LD_LIBRARY_PATH="$lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" mpv \
    --demuxer-lavf-o=merge_mvc=1 --vd=libedge264 --hwdec=no \
    --vf="lavfi=[$vf]" --title="$title" "$@" "${ins[0]}"
fi

# Weg 2: eigene Pipe (mvcmerge.py -> mvcdump -> mpv), nur Bild; Annahme 1080p mit 23,976 fps
if [[ ${ins[0],,} =~ \.(264|h264)$ ]]; then
  feed() { cat "${ins[0]}"; }
else
  feed() { python3 -I "$dir/mvcmerge.py" "${ins[@]}" - 2>/dev/null; }
fi
feed | "$dir/mvcdump" - 2>/dev/null | mpv \
  --demuxer=rawvideo --demuxer-rawvideo-w=3840 --demuxer-rawvideo-h=1080 \
  --demuxer-rawvideo-mp-format=yuv420p --demuxer-rawvideo-fps=23.976 \
  --vf="lavfi=[$vf]" --title="$title" "$@" -
