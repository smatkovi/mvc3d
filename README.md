# mvc3d – Blu-ray 3D (H.264 MVC) playback on Linux

Experimental tools to decode the stereoscopic (MVC) video of **unencrypted** Blu-ray 3D
streams on Linux and show it on a 3D projector, TV or polarized monitor.
VLC, mpv and FFmpeg only decode the base view (2D); this project decodes both eyes
using the [edge264](https://github.com/tvlabs/edge264) decoder.

> Status: experimental, tested on a 23 s clip (both eyes bit-exact against the reference
> decode). Not yet tested on a full movie from disc. This project does **not** handle AACS/BD+ decryption.

## How it works

A Blu-ray 3D stores the left eye (PID `0x1011`, normal H.264) and the right eye
(PID `0x1012`, H.264 MVC dependent view) as separate streams. On disc they are either
interleaved in one `BDMV/STREAM/SSIF/xxxxx.ssif` file or split into two `.m2ts` files.

Two ways to play them:

1. **Patched FFmpeg** (recommended, with audio, subtitles and seeking) – `patches/ffmpeg-mvc.patch` adds
   - a `libedge264` decoder that outputs both eyes in one frame (side by side by default),
   - a `merge_mvc` option to the MPEG-TS demuxer that appends each dependent-view packet to its base-view packet.
   mpv can use these libraries directly if their libavcodec major version matches the one mpv was built against.
2. **Stand-alone pipe** (video only): `mvcmerge.py` → `mvcdump` → mpv.

## Build

```sh
git clone --recursive https://github.com/smatkovi/mvc3d.git
cd mvc3d
make                 # edge264 + mvcdump (stand-alone pipe)
./build-ffmpeg.sh    # optional: patched FFmpeg in ./prefix (takes a few minutes)
```

Needs: gcc, make, nasm, pkg-config, python3, mpv.

## Usage

```sh
# recommended: SSIF with the patched FFmpeg (audio + seeking)
./mvcplay.sh /path/to/BDMV/STREAM/SSIF/00009.ssif tab-half --fs

# two separate files or an already merged stream (video only)
./mvcplay.sh BDMV/STREAM/00009.m2ts BDMV/STREAM/00010.m2ts tab-half
python3 mvcmerge.py BDMV/STREAM/SSIF/00009.ssif movie.264      # merge once, play later

# patched FFmpeg directly, e.g. convert to a half top-and-bottom file for a 3D TV
LD_LIBRARY_PATH=prefix/lib prefix/bin/ffmpeg -merge_mvc 1 -c:v libedge264 -i 00009.ssif \
    -vf "stereo3d=sbsl:abl,scale=1920:1080,setsar=1" -c:v libx264 -crf 18 -c:a copy out_tab.mkv
```

`libedge264` option `stereo_layout`: `sbs` (default, 3840×1080), `tab`, `left`, `right`.

### Output modes

| Mode | Output | Use for |
|---|---|---|
| `tab-half` | 1920×1080, eyes stacked, half height | **Polarized (passive) displays/projectors** – recommended |
| `sbs-half` | 1920×1080, eyes side by side, half width | displays that only accept half-SBS |
| `tab` / `sbs` | 1920×2160 / 3840×1080, full resolution | full-res TAB/SBS inputs, dual-projector setups |
| `rows` | 1920×1080, alternating rows L/R | polarized monitors **without** a 3D mode (fullscreen, unscaled) |
| `anaglyph` | red/cyan | testing without 3D hardware |
| `left` / `right` | single eye (2D) | |

Append `-swap` (e.g. `tab-half-swap`) to swap the eyes.

### Why top-and-bottom on polarized displays?

A passive (polarized) display shows each eye on every other row, so each eye only
gets half the vertical resolution anyway. Half top-and-bottom drops exactly that half
and keeps full horizontal resolution. Half side-by-side drops half the horizontal
resolution, and the display *then* drops half the rows as well – each eye ends up with a quarter.

## Files

| File | Purpose |
|---|---|
| `mvcplay.sh` | play in 3D with mpv; uses the patched FFmpeg for `.ssif`, else the pipe |
| `patches/ffmpeg-mvc.patch` | FFmpeg patch (`libedge264` decoder, mpegts `merge_mvc`), base commit in `patches/FFMPEG_BASE` |
| `build-ffmpeg.sh` | builds edge264 + patched FFmpeg into `./prefix` |
| `mvcmerge.py` | streaming merge of base + dependent view (SSIF or `.m2ts` pair), paired by PTS, strips NAL 24 |
| `mvcdump.c` | decode a merged stream (file or stdin) with edge264, write side-by-side YUV420p to stdout |
| `tsdemux.py` | extract a single PID's elementary stream (debug helper) |
| `nalstat.py` | count NAL unit types in an Annex-B stream (debug helper) |

## Known issues

- edge264 multithreading (`MVC_THREADS=0`, `edge264_threads`) hangs at end-of-stream flush; single-thread is used (≈50 fps for 1080p, enough for real time).
- In an SSIF, both views carry their own PAT/PMT on the same PID; FFmpeg logs continuity-counter warnings for these tables, which are harmless.
- `mvcplay.sh` pipe mode assumes 1080p at 23.976 fps.

## Roadmap

1. Test with full movies from disc
2. Clean up the FFmpeg patch and propose it upstream
3. Native MVC support in FFmpeg's own H.264 decoder

## License

Scripts and tools: BSD-2-Clause (same as edge264). The FFmpeg patch is under FFmpeg's LGPL 2.1+; a build with `--enable-gpl` (needed for the `stereo3d` filter) is GPL 2+. Code comments are partly in German.
