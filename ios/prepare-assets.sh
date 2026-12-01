#!/bin/bash
set -euo pipefail
assets=ios/App/Assets.xcassets
mkdir -p "$assets/Header.imageset" "$assets/AppIcon.appiconset"
cp app/src/main/res/drawable-nodpi/wreader_header_transparent.png "$assets/Header.imageset/header.png"
sips -z 1024 1024 store-assets/wreader-folder-style-512.png --out "$assets/AppIcon.appiconset/icon.png" >/dev/null
echo '{"info":{"author":"xcode","version":1}}' > "$assets/Contents.json"
echo '{"images":[{"filename":"header.png","idiom":"universal"}],"info":{"author":"xcode","version":1}}' > "$assets/Header.imageset/Contents.json"
echo '{"images":[{"filename":"icon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}' > "$assets/AppIcon.appiconset/Contents.json"
