#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
echo "→ Swift tests (MyNotchTestRunner)…"
swift run MyNotchTestRunner
echo "→ Python CLI tests…"
python3 -m unittest discover -s tests -v
