#!/bin/bash
set -euo pipefail
toolchain="$DEVELOPER_DIR/Toolchains/XcodeDefault.xctoolchain"
tool="$toolchain/usr/bin/appintentsmetadataprocessor"
files="$1"
bundle="$2"
find "$PWD/Sources" -name '*.swift' > "$files/list"
echo "$files/values.swiftconstvalues" > "$files/values"
"$tool" --output "$bundle/Contents/Resources" --toolchain-dir "$toolchain" --module-name BlankSound --sdk-root "$(xcrun --show-sdk-path)" --xcode-version "$(xcodebuild -version | tail -1|awk '{print $NF}')" --platform-family macOS --deployment-target 15.0 --target-triple arm64-apple-macosx15.0 --source-file-list "$files/list" --swift-const-vals-list "$files/values" --bundle-identifier "$(plutil -extract CFBundleIdentifier raw "$bundle/Contents/Info.plist")" --binary-file "$bundle/Contents/MacOS/BlankSound" --deployment-aware-processing --no-app-shortcuts-localization
