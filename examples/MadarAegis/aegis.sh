#!/usr/bin/env bash
set -e
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"
if [ -x "../../bin/ring" ]; then
    export LD_LIBRARY_PATH="$SCRIPT_DIR/../../lib:$SCRIPT_DIR/../../bin:${LD_LIBRARY_PATH:-}"
    exec "../../bin/ring" aegis.ring "$@"
else
    exec ring aegis.ring "$@"
fi
