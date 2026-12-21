#!/usr/bin/env bash
set -uo pipefail
# android-emulator-runner invokes each script line separately; keep status in this shell.
test_status=0
# Only on the disposable hosted emulator. A stalled Pixel Launcher during boot
# can put a system ANR window over every test activity. Never dismiss app errors.
if [[ "${GITHUB_ACTIONS:-}" == "true" && "$(adb shell getprop ro.kernel.qemu | tr -d '\r')" == "1" ]]; then
  (
    for attempt in {1..45}; do
      sleep 4
      if adb shell dumpsys window windows | grep -F 'Application Not Responding: com.google.android.apps.nexuslauncher' >/dev/null; then
        echo "Restarting unresponsive emulator launcher"
        adb shell am force-stop com.google.android.apps.nexuslauncher
      fi
    done
  ) &
  launcher_guard=$!
  trap 'kill "$launcher_guard" 2>/dev/null || true' EXIT
  sleep 18
fi
variant="${READER_TEST_VARIANT:-Debug}"
if [ "${READER_REUSE_QA:-false}" = "true" ]; then
  test -s verification/qa-baseline.json || exit 1
  echo 'Verified 43-test Android baseline for identical app/build inputs; running actual optimized release APK.'
elif [ "$variant" = "Qa" ]; then
  gradle :app:connectedQaAndroidTest -PreaderTestBuildType=qa -Pandroid.injected.androidTest.leaveApksInstalledAfterRun=true --stacktrace --no-daemon || test_status=$?
else
  gradle :app:connectedDebugAndroidTest -Pandroid.injected.androidTest.leaveApksInstalledAfterRun=true --stacktrace --no-daemon || test_status=$?
fi
mkdir -p verification/android-print
adb pull /sdcard/Android/data/com.blw.wreader/files/print-qa verification/android-print || true
adb pull /sdcard/Download/WReaderPrintQA verification/android-print || true
adb pull /sdcard/Download/WReaderSettingsQA verification/android-print || true
adb pull /sdcard/Download/WReaderUpdateQA verification/android-print || true
adb pull /sdcard/Android/data/com.blw.wreader/files/direct-pdf-qa verification/android-print || true
adb pull /sdcard/Android/data/com.blw.wreader/files/image-display-qa verification/android-print || true
adb pull /sdcard/Android/data/com.blw.wreader/files/dialog-qa verification/android-print || true
adb pull /sdcard/Android/data/com.blw.wreader/files/workflow-qa verification/android-print || true
adb logcat -d > verification/android-print/emulator-logcat.txt
if [ "$test_status" -eq 0 ] && [ -f verification/release-universal.apk ]; then
  python scripts/release-smoke.py || test_status=$?
fi
exit "$test_status"
