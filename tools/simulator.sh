#!/bin/bash
# Tries the app on a simulated iPhone and iPad:  tools/simulator.sh <Jamar.app> <folder for the results>
set -u
app=$1; out=$2; id=io.github.dqfc.jamar
mkdir -p "$out"
xcrun simctl list devices available > "$out/devices.txt"
pick() { xcrun simctl list devices available | grep -E "$1" | head -1 | grep -oE '[0-9A-F-]{36}'; }
phone=$(pick '^ +iPhone [0-9]+ Pro \('); pad=$(pick '^ +iPad Pro 1[13]-inch')
for device in "$phone" "$pad"; do xcrun simctl boot "$device" & done; wait
for device in "$phone" "$pad"; do xcrun simctl bootstatus "$device" > /dev/null; xcrun simctl install "$device" "$app"; done

shot() {  # name, device, arguments
  local name=$1 device=$2; shift 2
  xcrun simctl launch --terminate-running-process "$device" $id "$@" > /dev/null || echo "::warning::$name did not start"
  sleep 5
  xcrun simctl io "$device" screenshot "$out/$name.png" > /dev/null 2>&1
}
# First the real test: play, export, import.
xcrun simctl launch --terminate-running-process --console-pty "$phone" $id -page song -check YES > "$out/console.txt" 2>&1 &
sleep 30
cat "$(xcrun simctl get_app_container "$phone" $id data)/Documents/check.txt" | tee "$out/check.txt" || echo "::warning::The self check did not finish"

phone_shots() {
  shot phone-song "$phone" -page song -landscape YES
  shot phone-notes "$phone" -page notes -track 4 -landscape YES
  shot phone-steps "$phone" -page notes -track 0 -landscape YES
  shot phone-keys "$phone" -page notes -track 4 -keys YES -landscape YES
  shot phone-mixer "$phone" -page mixer -landscape YES
  shot phone-portrait-instrument "$phone" -page song -track 4 -sheet instrument
}
pad_shots() {
  shot pad-files "$pad" -page song -sheet files
  shot pad-notes "$pad" -page notes -track 4 -landscape YES
  shot pad-keys "$pad" -page song -track 0 -keys YES -landscape YES
  shot pad-mixer "$pad" -page mixer
  shot pad-instrument "$pad" -page song -track 4 -sheet instrument
  shot pad-effects "$pad" -page song -track 2 -sheet effects
}
phone_shots & pad_shots & wait
cp ~/Library/Logs/DiagnosticReports/Jamar* "$out/" 2> /dev/null || true
ls -l "$out"
