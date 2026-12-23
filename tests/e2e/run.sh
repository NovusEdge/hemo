#!/usr/bin/env bash
# Usage: tests/e2e/run.sh [BINARY]
set -euo pipefail
dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
for script in install cancel self display; do
    "$dir/$script.sh" "$@"
done
