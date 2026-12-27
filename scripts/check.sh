#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
cp App/UFIConfig.plist "$tmp/"
swiftc App/Protocol.swift App/VoiceTypes.swift App/Daily.swift App/Client.swift Tests/ProtocolTests.swift -o "$tmp/protocol"
"$tmp/protocol"
swiftc App/Protocol.swift App/Daily.swift Tests/UsageTests.swift -o "$tmp/usage"
"$tmp/usage"
swiftc App/Protocol.swift App/VoiceTypes.swift Tests/VoiceTests.swift -o "$tmp/voice"
"$tmp/voice"
python3 Tests/BootTest.py
python3 Tests/PreviewTest.py
python3 Tests/VoiceInventory.py
node --check Relay/relay.cjs
(cd VoiceBridge && go test ./...)
