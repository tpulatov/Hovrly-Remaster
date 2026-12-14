#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
WORK=$(mktemp -d "${TMPDIR:-/tmp}/hovrly-tests.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
SOURCES=()
for file in Sources/Hovrly/*.swift; do
    [[ "$file" == */main.swift ]] || SOURCES+=("$file")
done
swiftc "${SOURCES[@]}" Tests/main.swift -o "$WORK/tests"
"$WORK/tests"
