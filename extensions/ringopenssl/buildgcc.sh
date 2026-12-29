#!/usr/bin/env bash
set -e
gcc -c -fpic -O2 ring_vmopenssl.c -I "$PWD/../../language/include"
gcc -shared -o "$PWD/../../lib/libring_openssl.so" ring_vmopenssl.o -L "$PWD/../../lib" -lring -lssl -lcrypto
rm -f ring_vmopenssl.o

 


