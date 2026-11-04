#!/usr/bin/env python3
"""動画を anim.go が再生する独自形式 (16 色パレット + 差分 RLE) へ変換する。

usage: video2anim.py INPUT.mp4 OUTPUT.bin [--crop W:H:X:Y] [--size W:H] [--fps N]
要 ffmpeg と Pillow。

形式 (リトルエンディアン)
  u16 フレーム数 / u8 幅 / u8 高さ / 16 x RGB565(BE) パレット
  フレームごとに u16 バイト長 + トークン列 (ピクセルは行優先、1 画素 = 4bit 色番号)
    0x00-0x7F       : 前フレームと同じ画素が (b+1) 個続く
    0x80|色, n      : 色番号 `色` の画素が (n+1) 個続く
  先頭フレームは前フレームなしのキーフレーム。
"""
import argparse
import glob
import os
import struct
import subprocess
import tempfile

from PIL import Image

ap = argparse.ArgumentParser()
ap.add_argument("input")
ap.add_argument("output")
ap.add_argument("--crop", default="486:608:477:240")
ap.add_argument("--size", default="96:120")
ap.add_argument("--fps", type=int, default=10)
ap.add_argument("--bg", default="245,115,15", help="緑背景を置き換える色 R,G,B (空文字で置き換えない)")
ap.add_argument("--tol", type=int, default=1200, help="前フレームの色を維持する色差(二乗)の許容値")
args = ap.parse_args()

W, H = map(int, args.size.split(":"))
cw, ch, cx, cy = args.crop.split(":")

def replace_green(im, bg):
    """グリーンバックをクロマキー合成で bg に置き換える (縁の緑かぶりも除く)。"""
    out = []
    for r, g, b in im.getdata():
        m = max(r, b)
        a = min(1.0, max(0.0, (g - m - 30) / 80))
        if a > 0:
            g = min(g, m)
        out.append((round(r * (1 - a) + bg[0] * a),
                    round(g * (1 - a) + bg[1] * a),
                    round(b * (1 - a) + bg[2] * a)))
    res = Image.new("RGB", im.size)
    res.putdata(out)
    return res


with tempfile.TemporaryDirectory() as tmp:
    subprocess.run(
        ["ffmpeg", "-v", "error", "-y", "-i", args.input, "-vf",
         f"fps={args.fps},crop={cw}:{ch}:{cx}:{cy},scale={W}:{H}:flags=lanczos",
         os.path.join(tmp, "f%04d.png")],
        check=True, stdin=subprocess.DEVNULL)
    files = sorted(glob.glob(os.path.join(tmp, "f*.png")))
    frames = [Image.open(f).convert("RGB") for f in files]
    for f in frames:
        f.load()
if args.bg:
    bg = tuple(int(v) for v in args.bg.split(","))
    frames = [replace_green(f, bg) for f in frames]

# 全フレームから間引いたモンタージュで共通パレットを作る
samples = frames[:: max(1, len(frames) // 24)]
mont = Image.new("RGB", (W, H * len(samples)))
for i, s in enumerate(samples):
    mont.paste(s, (0, i * H))
palimg = mont.quantize(colors=16, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE)
pal = palimg.getpalette()[: 16 * 3]
pal += [0] * (48 - len(pal))
colors = [tuple(pal[i * 3 : i * 3 + 3]) for i in range(16)]


def d2(a, b):
    return (a[0] - b[0]) ** 2 + (a[1] - b[1]) ** 2 + (a[2] - b[2]) ** 2


def encode(cur, prev):
    out = bytearray()
    n = W * H
    i = 0
    while i < n:
        if prev is not None and cur[i] == prev[i]:
            j = i
            while j < n and j - i < 128 and cur[j] == prev[j]:
                j += 1
            out.append(j - i - 1)
        else:
            j = i
            while j < n and j - i < 256 and cur[j] == cur[i] and (prev is None or cur[j] != prev[j]):
                j += 1
            out += bytes([0x80 | cur[i], j - i - 1])
        i = j
    return bytes(out)


prev = None
prev_idx = None
body = bytearray()
for fr in frames:
    q = fr.quantize(palette=palimg, dither=Image.Dither.NONE)
    idx = list(q.getdata())
    if prev_idx is not None:
        src = list(fr.getdata())
        for i, v in enumerate(idx):
            p = prev_idx[i]
            if v != p and d2(src[i], colors[p]) <= args.tol:
                idx[i] = p
    data = encode(idx, prev_idx)
    body += struct.pack("<H", len(data)) + data
    prev_idx = idx

head = struct.pack("<HBB", len(frames), W, H)
for r, g, b in colors:
    v = ((r >> 3) << 11) | ((g >> 2) << 5) | (b >> 3)
    head += struct.pack(">H", v)

with open(args.output, "wb") as f:
    f.write(head + body)
print(f"{len(frames)} frames, {len(head) + len(body)} bytes")
