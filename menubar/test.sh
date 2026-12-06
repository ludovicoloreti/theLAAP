#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
TMP_TEST=$(mktemp -d)
trap 'rm -rf "$TMP_TEST"' EXIT
# Compile the actual app classes with a test entry point instead of app.run().
swiftc -warnings-as-errors -target "$(uname -m)-apple-macosx13.0" theLAAP.swift StatoMenu.swift tests/main.swift -o "$TMP_TEST/tests" -framework Cocoa -framework WebKit -framework UserNotifications
"$TMP_TEST/tests"
