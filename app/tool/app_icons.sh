#!/usr/bin/env bash
# Generuje ikony aplikacji (iOS, Android, README) i grafiki sklepowe
# (fastlane/metadata/android) z docs/brand/*.svg.
# Wymaga macOS (SVG renderuje AppKit przez swift) i Pythona z Pillow.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
swift "$ROOT/app/tool/render_svg.swift" "$ROOT/docs/brand/icon.svg" "$TMP/icon.png" 1024
swift "$ROOT/app/tool/render_svg.swift" "$ROOT/docs/brand/icon-foreground.svg" "$TMP/fg.png" 1024
for lang in pl en; do
  swift "$ROOT/app/tool/render_svg.swift" "$ROOT/docs/brand/feature-graphic-$lang.svg" "$TMP/feature-$lang.png" 1024 500
done
cd "$ROOT"
python3 - "$TMP" <<'PY'
import os, re, sys
from PIL import Image, ImageDraw
tmp = sys.argv[1]
src = Image.open(f'{tmp}/icon.png').convert('RGB')
fg = Image.open(f'{tmp}/fg.png').convert('RGBA')
def save(img, size, path): img.resize((size, size), Image.LANCZOS).save(path, optimize=True)
ios = 'app/ios/Runner/Assets.xcassets/AppIcon.appiconset'
for f in os.listdir(ios):
    m = re.match(r'Icon-App-([\d.]+)x[\d.]+@(\d)x\.png', f)
    if m: save(src, round(float(m[1]) * int(m[2])), f'{ios}/{f}')
res = 'app/android/app/src/main/res'
for dens, k in {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}.items():
    save(src, int(48 * k), f'{res}/mipmap-{dens}/ic_launcher.png')
    save(fg, int(108 * k), f'{res}/mipmap-{dens}/ic_launcher_foreground.png')
save(src, 512, 'docs/brand/icon-512.png')
big = src.resize((256, 256), Image.LANCZOS).convert('RGBA')
mask = Image.new('L', (1024, 1024), 0)
ImageDraw.Draw(mask).rounded_rectangle((0, 0, 1023, 1023), radius=230, fill=255)
big.putalpha(mask.resize((256, 256), Image.LANCZOS))
big.save('docs/brand/icon-rounded-256.png', optimize=True)
# Sklep: ikona 512 i grafika nagłówkowa bez kanału alfa (Play jej nie przyjmie).
meta = 'fastlane/metadata/android'
for lang, locale in (('pl', 'pl-PL'), ('en', 'en-US')):
    os.makedirs(f'{meta}/{locale}/images', exist_ok=True)
    save(src, 512, f'{meta}/{locale}/images/icon.png')
    Image.open(f'{tmp}/feature-{lang}.png').convert('RGB').save(f'{meta}/{locale}/images/featureGraphic.png', optimize=True)
PY
# Zrzuty ekranu są z polskiego interfejsu, więc trafiają tylko do pl-PL.
mkdir -p "$ROOT/fastlane/metadata/android/pl-PL/images/phoneScreenshots"
cp "$ROOT"/docs/screenshots/*.png "$ROOT/fastlane/metadata/android/pl-PL/images/phoneScreenshots/"
echo "Ikony i grafiki wygenerowane."
