#!/bin/bash
set -euo pipefail
assets=ios/App/Assets.xcassets
mkdir -p "$assets/Header.imageset" "$assets/AppIcon.appiconset"
cp app/src/main/res/drawable-nodpi/wreader_header_transparent.png "$assets/Header.imageset/header.png"
sips -z 1024 1024 store-assets/wreader-folder-style-512.png --out "$assets/AppIcon.appiconset/icon.png" >/dev/null
echo '{"info":{"author":"xcode","version":1}}' > "$assets/Contents.json"
echo '{"images":[{"filename":"header.png","idiom":"universal"}],"info":{"author":"xcode","version":1}}' > "$assets/Header.imageset/Contents.json"
echo '{"images":[{"filename":"icon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}' > "$assets/AppIcon.appiconset/Contents.json"
# Reuse the ScanCabinet artwork shown in the Android Tools tab.
python3 - <<'PY'
import json
import xml.etree.ElementTree as ET
from pathlib import Path

source = ET.parse("app/src/main/res/drawable/scancabinet_logo.xml").getroot()
android = "{http://schemas.android.com/apk/res/android}"
svg = ET.Element("svg", xmlns="http://www.w3.org/2000/svg", viewBox="0 0 108 108", width="108", height="108")
for path in source.findall("path"):
    ET.SubElement(svg, "path", fill=path.get(android + "fillColor"), d=path.get(android + "pathData"))
destination = Path("ios/App/Assets.xcassets/ScanCabinet.imageset")
destination.mkdir(exist_ok=True)
ET.ElementTree(svg).write(destination / "ScanCabinet.svg", encoding="utf-8")
(destination / "Contents.json").write_text(json.dumps({"images":[{"idiom":"universal","filename":"ScanCabinet.svg"}],"info":{"author":"xcode","version":1},"properties":{"preserves-vector-representation":True}}))
PY
# Use the exact Android Office renderer and its pinned dependency versions.
bash scripts/prepare-office-assets.sh
mkdir -p ios/Resources
mkdir -p ios/Resources/Office
cp -R app/src/main/assets/office/. ios/Resources/Office/
python3 - <<'PY'
from pathlib import Path
p = Path('ios/Resources/Office/reader.js')
s = p.read_text()
a = s.index("const type=new URLSearchParams(location.search)")
b = s.index("if(!buf.byteLength)", a)
s = s[:a] + """const type=document.documentElement.dataset.format;
        const encoded=await window.webkit.messageHandlers.documentBytes.postMessage(type);
        const binary=atob(encoded);
        const buf=Uint8Array.from(binary,c=>c.charCodeAt(0)).buffer;
        """ + s[b:]
p.write_text(s)
for name in ('word','excel'):
    html = p.with_name('reader.html').read_text().replace('<html lang="en">','<html lang="en" data-format="'+name+'">')
    p.with_name(name+'.html').write_text(html)
PY
cp ios/Formats/structured.js ios/Resources/Office/
for format in txt csv epub odt pptx; do
  sed "s/data-format=\"FORMAT\"/data-format=\"$format\"/" ios/Formats/structured.html > "ios/Resources/Office/$format.html"
done
