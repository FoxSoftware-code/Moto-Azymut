#!/usr/bin/env bash
# Kopiuje profile/*.json do assetow aplikacji.
#
# Flutter potrafi pakowac tylko assety lezace w katalogu pakietu, wiec
# kopia jest nieunikniona. Zeby nie stala sie drugim zrodlem prawdy:
#   - edytuje sie WYLACZNIE profiles/*.json,
#   - ten skrypt zrzuca je do app/assets/profiles/,
#   - CI porownuje oba katalogi i nie przepusci rozjazdu.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$HERE/../profiles"
DST="$HERE/../app/assets/profiles"

mkdir -p "$DST"
changed=0
for f in "$SRC"/*.json; do
  name="$(basename "$f")"
  if ! cmp -s "$f" "$DST/$name"; then
    cp "$f" "$DST/$name"
    echo "  zaktualizowano $name"
    changed=1
  fi
done

# Profil skasowany w zrodle ma zniknac takze z assetow.
for f in "$DST"/*.json; do
  name="$(basename "$f")"
  if [ ! -f "$SRC/$name" ]; then
    rm "$f"
    echo "  usunieto $name"
    changed=1
  fi
done

if [ "$changed" -eq 0 ]; then
  echo "Assety profili sa aktualne."
else
  echo "Assety profili zsynchronizowane."
fi
