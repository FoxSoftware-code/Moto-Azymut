#!/bin/zsh
# Zrzuty ekranu do README z symulatora iOS.
#
#     tool/screenshots_ios.sh [udid symulatora] [adres instancji]
#
# Domyślnie: pierwszy uruchomiony symulator i http://127.0.0.1:8080 (stos
# z docker compose; symulator dzieli sieć z hostem). Scenariusz jest
# w integration_test/screenshots_test.dart, trasa jazdy w nawigacji
# w integration_test/screenshots_route.txt (pierwsze 5 km z Kielc, z grafu
# instancji dla świętokrzyskiego).
#
# Licencja: Apache-2.0 (jak reszta skryptów).

set -euo pipefail
cd "${0:A:h}/.."

SIM=${1:-$(xcrun simctl list devices booted -j \
  | python3 -c 'import json,sys
d=json.load(sys.stdin)["devices"]
print(next(x["udid"] for v in d.values() for x in v if x["state"]=="Booted"))')}
INSTANCE=${2:-http://127.0.0.1:8080}
BUNDLE=org.motorouter.motoRouter
OUT=${0:A:h}/../../docs/screenshots
FLAG=$(mktemp -t moto-screenshots)

cleanup() {
  rm -f "$FLAG"
  xcrun simctl location "$SIM" clear >/dev/null 2>&1 || true
  xcrun simctl status_bar "$SIM" clear >/dev/null 2>&1 || true
}
trap cleanup EXIT

mkdir -p "$OUT"
curl -sf -m 5 "$INSTANCE/instance.json" >/dev/null \
  || { echo "Instancja nie odpowiada pod $INSTANCE" >&2; exit 1; }

# Pasek stanu jak z materiałów prasowych: nie 23:47 i 12% baterii.
xcrun simctl status_bar "$SIM" override --time 9:41 \
  --dataNetwork wifi --wifiMode active --wifiBars 3 \
  --cellularMode active --cellularBars 4 \
  --batteryState charged --batteryLevel 100

# Jazda trasą, a nie `location set`: statyczna pozycja nie daje odczytów
# na czas i ekran jazdy zostaje na „Czekam na sygnał…”.
xcrun simctl location "$SIM" start --speed=8 \
  ${(f)"$(<integration_test/screenshots_route.txt)"}

# Zgoda na lokalizację co 2 s, przez cały przebieg. `flutter test` instaluje
# aplikację od nowa i zgodę zeruje, a systemowe okno zgody zasłoniłoby
# ekran i zatrzymało nawigację bez żadnego błędu.
(while [[ -f $FLAG ]]; do
  xcrun simctl privacy "$SIM" grant location "$BUNDLE" >/dev/null 2>&1 || true
  sleep 2
done) &

fvm flutter test integration_test/screenshots_test.dart -d "$SIM" \
  --dart-define=INSTANCE_URL="$INSTANCE" 2>&1 \
  | while IFS= read -r line; do
      print -r -- "$line"
      if [[ $line == *"SHOT "* ]]; then
        name=${line##*SHOT }
        xcrun simctl io "$SIM" screenshot "$OUT/$name.png" >/dev/null
        # Połowa rozdzielczości: README i tak pokazuje je małe.
        sips -Z 1434 "$OUT/$name.png" >/dev/null
        print -r -- ">> zrzut: $OUT/$name.png"
      fi
    done
