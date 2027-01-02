#!/bin/bash
# Reproduce the macOS CI checks locally without an Apple account or signing keys.
set -euo pipefail
cd "$(dirname "$0")/.."
build="$PWD/DerivedData"
mkdir -p "$build"

swift test
xcodebuild -version
project=(-project ASTRA.xcodeproj -scheme ASTRA -derivedDataPath "$build" CODE_SIGNING_ALLOWED=NO)
xcodebuild "${project[@]}" -configuration Debug -destination 'generic/platform=iOS Simulator' build
xcodebuild "${project[@]}" -configuration Release -destination 'generic/platform=iOS' build

app="$build/Build/Products/Release-iphoneos/ASTRA.app"
for resource in LWDetrTiny.mlmodelc EfficientViT.mlmodelc workspace.jpg living-room.jpg room-LICENSE.txt; do
  test -e "$app/$resource" || { echo "Missing in ASTRA.app: $resource"; exit 1; }
done

out=$(mktemp -d)
xcrun coremlcompiler compile Models/LWDetrTiny.mlpackage "$out"
xcrun coremlcompiler compile Models/EfficientViT.mlpackage "$out"
xcrun swiftc -swift-version 5 ASTRA/Core/Assistant.swift ASTRA/ObjectDetector.swift \
  Tools/CheckModels.swift -o "$out/check-models"
"$out/check-models"
xcrun swiftc -swift-version 5 ASTRA/Core/Assistant.swift ASTRA/Core/Glass.swift \
  ASTRA/TextReader.swift Tools/CheckSigns.swift -o "$out/check-signs"
"$out/check-signs"

# This is an unsigned iPhone build, not the simulator binary.
mkdir "$out/Payload"
ditto "$app" "$out/Payload/ASTRA.app"
ditto -c -k --keepParent "$out/Payload" "$build/ASTRA-unsigned.ipa"
