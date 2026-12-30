#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
python3 Tests/controller.py
node Tests/BridgeTest.cjs
node Tests/OAuthTest.cjs
node Tests/PanelTest.cjs
node Tests/ComposerTest.cjs
node Tests/EngineTest.cjs
swiftc -swift-version 5 -O -target arm64-apple-macosx14.0 -module-cache-path "$tmp/cache" Sources/{Controller,Audio}.swift Tests/AudioTest.swift -o "$tmp/audio"
"$tmp/audio"
swiftc -swift-version 5 -O -target arm64-apple-macosx14.0 -module-cache-path "$tmp/cache" Sources/{Controller,Audio,Studio}.swift Tests/StudioTest.swift -o "$tmp/studio"
"$tmp/studio"
swiftc -swift-version 5 -O -target arm64-apple-macosx14.0 -module-cache-path "$tmp/cache" -D TESTING Sources/{Controller,Audio,Studio,Session,Suno}.swift Tests/WorkflowTest.swift -o "$tmp/workflow"
"$tmp/workflow"
swiftc -swift-version 5 -O -target arm64-apple-macosx14.0 -module-cache-path "$tmp/cache" Sources/{Controller,Audio,Studio,Session,Suno,View}.swift Tests/Preview.swift -o "$tmp/preview"
"$tmp/preview" "$tmp"
for i in {0..16}; do test -s "$tmp/screen$i.png"; done
echo "PASS 17 offscreen SwiftUI states including compact prompts, review and window presets"
