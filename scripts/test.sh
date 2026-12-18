#!/bin/bash
# Runs the engine checks. They work on temporary folders, never on the home folder.
set -euo pipefail
cd "$(dirname "$0")/../Packages/CleanCore"
swift test "$@"
