#!/usr/bin/env bash
set -euo pipefail
mkdir -p verification/banner
adb install -r -t app/build/outputs/apk/qa/app-qa.apk
adb install -r -t app/build/outputs/apk/androidTest/qa/app-qa-androidTest.apk
adb shell am instrument -w -e class com.blw.documentreader.BannerSpacingTest com.blw.wreader.test/androidx.test.runner.AndroidJUnitRunner | tee verification/banner/result.txt
adb pull /sdcard/Android/data/com.blw.wreader/files/workflow-qa verification/banner
grep -F 'OK (1 test)' verification/banner/result.txt
python - <<'PY'
from pathlib import Path
from PIL import Image
photos = list(Path('verification/banner').rglob('*.png'))
assert len(photos) == 18, len(photos)
for file in photos:
    w,h = Image.open(file).size
    print(file.name,w,h)
    assert (w>h) == ('landscape' in file.name)
PY
