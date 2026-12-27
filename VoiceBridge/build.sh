#!/bin/sh
set -eu
cd "$(dirname "$0")"
export GOOS=linux GOARCH=arm64 CGO_ENABLED=0
temp=$(mktemp)
trap 'unlink "$temp"' EXIT
go build -buildvcs=false -trimpath -ldflags='-s -w' -o "$temp" .
gzip -n -9 -c "$temp" > ../App/VoiceBridge.bin
shasum -a 256 "$temp" | cut -d' ' -f1 > ../App/VoiceHash.txt
