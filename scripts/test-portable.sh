#!/bin/sh
# Cloud-compatible checks. These never launch the app or write real user hooks.
set -eu
cd "$(dirname "$0")/.."
for script in scripts/build-common.sh scripts/build-studio.sh scripts/build-studio-controls.sh scripts/test-portable.sh; do
    sh -n "$script"
done
PYTHONDONTWRITEBYTECODE=1 python3 scripts/check-package.py
PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s integrations -p 'test_*.py'
