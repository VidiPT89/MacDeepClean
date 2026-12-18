#!/bin/bash
# Creates the sample home folder used by demo mode, to look at it or to try the engine by hand.
#   ./scripts/make-fixture.sh /tmp/macdeepclean-sample
# The folder must not exist yet. Add --small for files of a few kilobytes.
set -euo pipefail
cd "$(dirname "$0")/../Packages/CleanCore"
if [ $# -lt 1 ]; then
  echo "usage: $0 <new-folder> [--small]" >&2
  exit 64
fi
swift run -c release make-fixture "$@"
