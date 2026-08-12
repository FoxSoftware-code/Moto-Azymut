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

changed=0

# Dwa katalogi, ta sama zasada: profiles/ to custom modele GraphHoppera dla
# instancji, profiles/offline/ to ich odpowiedniki dla silnika na telefonie.
sync_dir() {
  local src="$1" dst="$2" etykieta="$3"
  mkdir -p "$dst"
  for f in "$src"/*.json; do
    [ -e "$f" ] || continue
    local name
    name="$(basename "$f")"
    if ! cmp -s "$f" "$dst/$name"; then
      cp "$f" "$dst/$name"
      echo "  zaktualizowano $etykieta$name"
      changed=1
    fi
  done

  # Profil skasowany w zrodle ma zniknac takze z assetow.
  for f in "$dst"/*.json; do
    [ -e "$f" ] || continue
    local name
    name="$(basename "$f")"
    if [ ! -f "$src/$name" ]; then
      rm "$f"
      echo "  usunieto $etykieta$name"
      changed=1
    fi
  done
}

sync_dir "$SRC" "$DST" ""
sync_dir "$SRC/offline" "$DST/offline" "offline/"

if [ "$changed" -eq 0 ]; then
  echo "Assety profili sa aktualne."
else
  echo "Assety profili zsynchronizowane."
fi
