#!/usr/bin/env bash
set -e
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MADAR_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"

gcc -c -fpic "$SCRIPT_DIR/../src/ringregex.c" -I "$MADAR_ROOT/language/include"
gcc -shared -o libringregex.so ringregex.o -L "$MADAR_ROOT/lib" -lring -lpcre2-8
rm -f ringregex.o

cp -f libringregex.so "$MADAR_ROOT/lib/libringregex.so"
cp -f libringregex.so "$MADAR_ROOT/bin/libringregex.so"
rm -f libringregex.so