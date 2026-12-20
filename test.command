#!/bin/bash
# Compiles RelicLens's logic modules and runs the offline test suite.
# Pass --online to also verify live public endpoints.
set -e
cd "$(dirname "$0")"

mkdir -p build/tests

LOGIC_FILES=()
for f in Recognition.swift DataStore.swift Updater.swift Market.swift Inventory.swift Trades.swift Rivens.swift Foundry.swift RelicPlanner.swift; do
  if [ -f "Sources/$f" ]; then
    LOGIC_FILES+=("Sources/$f")
  fi
done

xcrun -sdk macosx swiftc \
  -swift-version 5 \
  -warnings-as-errors \
  -target "$(uname -m)-apple-macos14.0" \
  "${LOGIC_FILES[@]}" \
  Tests/*.swift \
  -o build/tests/RelicLensTests

./build/tests/RelicLensTests "$@"
