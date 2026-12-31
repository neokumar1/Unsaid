#!/bin/bash
# Builds and runs every test, or those matching --filter.
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/swift.sh build --build-tests
scripts/swift.sh test --skip-build "$@"
