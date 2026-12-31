set -uo pipefail
status=0
gradle :app:connectedQaAndroidTest -PreaderTestBuildType=qa -Pandroid.testInstrumentationRunnerArguments.class=com.blw.documentreader.LifetimeOfferUiTest -Pandroid.injected.androidTest.leaveApksInstalledAfterRun=true --no-daemon || status=$?
adb pull /sdcard/Android/data/com.blw.wreader/files/lifetime-qa lifetime-qa || true
exit "$status"
