#!/bin/bash
# Runs UI tests of this checkout in an iPhone simulator without a Mac: about 40 to 100 seconds per test.
#
#   tools/ui-tests-linux/run.sh PersonScreenshotTests MRayScreenshotTests/testNamesOnFacesDawn
#   LARGE_TEXT=1 tools/ui-tests-linux/run.sh PersonAccessibilityScreenshots
#
# Pictures, logs and recordings land in $OUT (default: build/ui-tests). Exit codes: 0 passed, 1 a test failed,
# 3 the simulator is not free now.
#
# APP=path/Marquee.app takes an app that was built for the simulator elsewhere, as on a build machine.
# LARGE_TEXT=1 does what CI's accessibility pass does (accessibility-large text and Increase Contrast).
# RemoteScreenshotTests are left out: they need the LumaRemoteFakeTV package, which is not built here.
# BackupPickerTests need a Mac (`ios.yml` with `tests`): the Files screens crash in this simulator.
set -euo pipefail
[ $# -gt 0 ] || { sed -n '2,13p' "$0"; exit 2; }

root=$(cd "$(dirname "$0")/../.." && pwd)
tools=${IOS_TOOLCHAIN:-/data/home/toolchains/ios}
host=${SIMULATOR_HOST:-iphone-simulator}
# Where the same Xcode files are on the simulator's machine.
host_platforms=${SIMULATOR_PLATFORMS:-/srv/cody-tools/root$tools/xtool-config/components/xcode/Xcode.app/Contents/Developer/Platforms}
out=${OUT:-$root/build/ui-tests}
work=$root/build/ui-tests-linux
folder=marquee-ui-tests

darwin=$tools/xtool-config/components/darwin-toolchain/bin
platform=$tools/xtool-config/components/xcode/Xcode.app/Contents/Developer/Platforms/iPhoneSimulator.platform/Developer
sdk=$platform/SDKs/iPhoneSimulator.sdk
runner=$work/MarqueeUITests-Runner.app
bundle=$runner/PlugIns/MarqueeUITests.xctest
mkdir -p "$work/resources" "$bundle" "$out"

# The compiler's own folder describes Dispatch for Linux and the SDK's lacks the C headers: one folder with the right
# half of each. Without explicit modules the compiler builds Foundation over and over and never ends.
if [ ! -e "$work/resources/clang" ]; then
    ln -sfn "$sdk"/usr/lib/swift/* "$work/resources/"
    ln -sfn "$(readlink -f "$tools/swift/usr/lib/swift/clang")" "$work/resources/clang"
fi
compile() {
    "$tools/swift/usr/bin/swiftc" -swift-version 6 -target arm64-apple-ios27.0-simulator -sdk "$sdk" \
        -explicit-module-build -resource-dir "$work/resources" -module-cache-path "$work/modules" \
        -Xcc -fmodule-map-file="$tools/swift/usr/lib/swift/shims/module.modulemap" \
        -F "$platform/Library/Frameworks" -I "$platform/usr/lib" -L "$platform/usr/lib" \
        -use-ld="$darwin/ld64.lld" -Xlinker -arch -Xlinker arm64 \
        -Xlinker -platform_version -Xlinker ios-simulator -Xlinker 27.0 -Xlinker 27.1 "$@" >"$work/compile.log" 2>&1 ||
        { grep -a "error:" "$work/compile.log" | sort -u | head -30; exit 1; }
}
plist() { # file, bundle identifier, name, extra entries
    python3 - "$@" <<'E'
import json, plistlib, sys
file, identifier, name, extra = sys.argv[1:]
plistlib.dump({
    "CFBundleIdentifier": identifier, "CFBundleExecutable": name, "CFBundleName": name,
    "CFBundleInfoDictionaryVersion": "6.0", "CFBundleShortVersionString": "1.0", "CFBundleVersion": "1",
    "CFBundleSupportedPlatforms": ["iPhoneSimulator"], "DTPlatformName": "iphonesimulator", "MinimumOSVersion": "27.0",
    **json.loads(extra),
}, open(file, "wb"))
E
}

cd "$root"
if [ ! -x "$runner/MarqueeUITests-Runner" ] || [ tools/ui-tests-linux/Runner.swift -nt "$runner/MarqueeUITests-Runner" ]; then
    echo "Compiling the runner"
    cp tools/ui-tests-linux/Runner.swift "$work/main.swift"
    compile -emit-executable -module-name MarqueeUITests_Runner "$work/main.swift" -o "$runner/MarqueeUITests-Runner"
    plist "$runner/Info.plist" com.nphil.marquee.uitests.xctrunner MarqueeUITests-Runner \
        '{"CFBundlePackageType": "APPL", "LSRequiresIPhoneOS": true, "UIDeviceFamily": [1], "UILaunchScreen": {}, "UIApplicationSceneManifest": {"UIApplicationSupportsMultipleScenes": false, "UISceneConfigurations": {}}}'
fi

echo "Compiling the tests"
rm -rf "$work/sources"
mkdir "$work/sources"
cp UITests/*.swift "$work/sources/"
rm -f "$work/sources/RemoteScreenshotTests.swift"
if [ -n "${LARGE_TEXT:-}" ]; then
    # The simulator's own text size setting reaches apps late or not at all; a launch argument always does.
    sed -i 's/^\( *\)"-marquee.tabBar", tabBar,$/&\n\1"-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL",/' \
        "$work/sources/UITestSupport.swift"
    grep -q UICTContentSizeCategory "$work/sources/UITestSupport.swift" || { echo "launch() in UITestSupport.swift has changed: large text not set"; exit 1; }
fi
compile -emit-library -module-name MarqueeUITests -enable-upcoming-feature MemberImportVisibility -Xlinker -bundle \
    "$work"/sources/*.swift -o "$bundle/MarqueeUITests"
plist "$bundle/Info.plist" com.nphil.marquee.uitests MarqueeUITests '{"CFBundlePackageType": "BNDL"}'
rsync -a --delete UITests/FakePlex "$bundle/"

# Built before the queue, so a waiting checkout has its app ready.
if [ -z "${APP:-}" ]; then
    echo "Building the app"
    "$tools/ios-check" --simulator "$root" >"$work/app.log" 2>&1 || { code=$?; tail -5 "$work/app.log"; exit $code; }
fi

# There is one simulator, and opening another checkout's app replaces this one: everything from here on is one at a time.
exec 9>/tmp/marquee-ui-tests.lock
flock -n 9 || { echo "Waiting for another checkout's tests to end"; flock 9; }
echo "Opening the simulator"
"$tools/ios-sim" open "${APP:-$root}" >"$work/app.log" 2>&1 || { code=$?; tail -5 "$work/app.log"; exit $code; }

only=
for test in "$@"; do only+=" --only-testing $(printf '%q' "MarqueeUITests/$test")"; done
ssh -o BatchMode=yes "$host" mkdir -p "$folder/bin"
rsync -aL -e 'ssh -o BatchMode=yes' "$darwin/lipo" "$host:$folder/bin/"
rsync -a --delete -e 'ssh -o BatchMode=yes' "$runner" "$host:$folder/"
[ -z "${LARGE_TEXT:-}" ] || "$tools/ios-sim" x ui increase_contrast enabled >/dev/null

# The terminal (-tt) ends the run over there when this script ends: one left over blocks the next for good.
# Without --timeout the simulator drops whatever has not run after half an hour, about 28 tests.
echo "Running"
code=0
ssh -tt -o BatchMode=yes "$host" "cd $folder && PATH=\$PWD/bin:\$HOME/bin:\$PATH XDG_RUNTIME_DIR=/run/user/\$(id -u) TEST_RUNNER_SCREENS_DIR=\$PWD/screens
    export PATH XDG_RUNTIME_DIR TEST_RUNNER_SCREENS_DIR
    rm -rf out screens; mkdir screens
    exec x86sim --phone iphone test --platform $host_platforms --app ../apps/Marquee.app --ui-test-runner MarqueeUITests-Runner.app$only --timeout 7200 --out out" \
    2>/dev/null </dev/null | tr -d '\r' >"$out/log" || code=$?
[ -z "${LARGE_TEXT:-}" ] || "$tools/ios-sim" x ui increase_contrast disabled >/dev/null
rsync -a --delete -e 'ssh -o BatchMode=yes' "$host:$folder/screens" "$host:$folder/out" "$out/"
grep -E "error: |^Test Case .*(passed|failed)|[0-9]+ tests: " "$out/log" | awk '!seen[$0]++' || tail -20 "$out/log"
echo "Pictures: $out/screens    Log and recordings: $out/out"
exit $code
