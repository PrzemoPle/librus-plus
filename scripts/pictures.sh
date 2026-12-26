#!/bin/bash
# Pictures of the app on made-up data, screen by screen, from a simulator.
# Fails when the app doesn't start or closes on one of the screens.
#
#   scripts/pictures.sh <simulator udid> <MojLibrus.app, Debug> <folder>
set -euo pipefail

UDID="$1"
APP="$2"
OUT="$3"
ID="$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$APP/Info.plist")"

mkdir -p "$OUT"
xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" >/dev/null
xcrun simctl status_bar "$UDID" override --time "9:41" --batteryState charged --batteryLevel 100
xcrun simctl install "$UDID" "$APP"

# The app leaves this file when its screen is up (Demo.swift).
READY="$(mktemp -d)/ready"
export SIMCTL_CHILD_PICTURE_READY="$READY"

# picture <name> <launch arguments…>
picture() {
  local name="$1" pid started="$SECONDS"
  shift
  rm -f "$READY"
  xcrun simctl terminate "$UDID" "$ID" 2>/dev/null || true
  pid="$(xcrun simctl launch "$UDID" "$ID" -AppleLanguages "(pl)" -AppleLocale pl_PL "$@" | awk '{print $NF}')"
  for _ in $(seq 180); do
    # A simulated app is an ordinary process of the Mac.
    if [ -e "$READY" ] || ! kill -0 "$pid" 2>/dev/null; then break; fi
    sleep 0.5
  done
  sleep 1
  if ! kill -0 "$pid" 2>/dev/null; then
    echo "::error::aplikacja zamknęła się na ekranie: $name"
    exit 1
  fi
  xcrun simctl io "$UDID" screenshot "$OUT/$name.png" >/dev/null 2>&1
  if [ ! -e "$READY" ]; then
    echo "::error::ekran nie otworzył się w półtorej minuty: $name"
    exit 1
  fi
  # Seconds since the start; the app's processor share, memory (KB) and processor time.
  echo "$name, $SECONDS s, $(ps -o %cpu=,rss=,time= -p "$pid" || true)" | tee -a "$OUT/pomiar.txt"
  ps -Ao %cpu,rss,time,comm -r | head -9 >> "$OUT/pomiar.txt" || true
  if [ $((SECONDS - started)) -gt 45 ]; then
    sample "$pid" 2 -file "$OUT/$name-sample.txt" >/dev/null 2>&1 || true
  fi
  if [ "$SECONDS" -gt 600 ]; then
    echo "::error::zdjęcia trwają ponad 10 minut, ostatnie: $name"
    exit 1
  fi
}

look() {
  xcrun simctl ui "$UDID" appearance "$1"
  xcrun simctl ui "$UDID" content_size "$2"
}

look light large
picture 01-logowanie
picture 02-pulpit -demo YES
picture 03-plan -demo YES -screen timetable
picture 04-oceny -demo YES -screen grades
picture 05-wiadomosci -demo YES -screen messages
picture 06-terminarz -demo YES -screen events
picture 07-frekwencja -demo YES -screen attendance
picture 08-ogloszenia -demo YES -screen announcements
picture 09-wiecej -demo YES -screen more
picture 31-widzety-male -screen widgets-small
picture 32-widzety-duze -screen widgets-large
picture 33-widzety-ekran-blokady -screen widgets-lock

look dark large
picture 11-ciemny-pulpit -demo YES
picture 12-ciemny-plan -demo YES -screen timetable
picture 34-ciemne-widzety-male -screen widgets-small

look light accessibility-large
picture 21-duzy-tekst-logowanie
picture 22-duzy-tekst-pulpit -demo YES
picture 23-duzy-tekst-plan -demo YES -screen timetable

look light large
