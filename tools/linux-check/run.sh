#!/bin/bash
# Checks the app on Linux. With a folder as argument, also draws its views there (SVG).
set -e
cd "$(dirname "$0")"
swift build
bin=$(swift build --show-bin-path)
cp -u "$PWD"/../../Jamar/Resources/Sounds/* "$bin/"        # copies, because the checks write files
export JAMAR_HOME=$(mktemp -d)
"$bin/App" "$@"
