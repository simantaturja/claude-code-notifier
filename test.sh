#!/bin/bash
# Test suite for claude-code-notifier. Builds the app, then verifies the CLI
# contract and the bundle's distribution readiness. Safe on CI: never posts a
# real notification unless ZCN_TEST_POST=1 (needs granted notification permission).
set -uo pipefail
cd "$(dirname "$0")"

BIN="ClaudeCodeNotifier.app/Contents/MacOS/claude-code-notifier"
PASS=0
FAIL=0

check() { # check <name> <expected-exit> <actual-exit>
    if [ "$2" -eq "$3" ]; then
        PASS=$((PASS + 1)); echo "ok    $1"
    else
        FAIL=$((FAIL + 1)); echo "FAIL  $1 (expected exit $2, got $3)"
    fi
}

check_contains() { # check_contains <name> <needle> <haystack>
    if [[ "$3" == *"$2"* ]]; then
        PASS=$((PASS + 1)); echo "ok    $1"
    else
        FAIL=$((FAIL + 1)); echo "FAIL  $1 (missing: $2)"
    fi
}

echo "== build =="
./build.sh >/dev/null || { echo "FAIL  build.sh"; exit 1; }
echo "ok    build.sh"

echo "== CLI contract =="
out=$("$BIN" --help); check "--help exits 0" 0 $?
check_contains "--help prints usage" "Usage:" "$out"
check_contains "--help documents --editor" "--editor" "$out"
out=$("$BIN" -h); check "-h exits 0" 0 $?

"$BIN" --bogus >/dev/null 2>&1; check "unknown flag exits 1" 1 $?
out=$("$BIN" --bogus 2>&1); check_contains "unknown flag names it" "unknown option: --bogus" "$out"

"$BIN" --title T --open >/dev/null 2>&1; check "trailing flag without value exits 1" 1 $?
out=$("$BIN" --title T --open 2>&1); check_contains "trailing flag error message" "--open requires a value" "$out"

"$BIN" --title T --editor >/dev/null 2>&1; check "trailing --editor exits 1" 1 $?

"$BIN" --message hi >/dev/null 2>&1; check "missing --title exits 1" 1 $?
out=$("$BIN" --message hi 2>&1); check_contains "missing title error message" "--title is required" "$out"

echo "== bundle / distribution readiness =="
archs=$(lipo -archs "$BIN")
check_contains "binary contains arm64" "arm64" "$archs"
check_contains "binary contains x86_64" "x86_64" "$archs"

minos=$(otool -l "$BIN" | awk '/LC_BUILD_VERSION/{f=1} f && /minos/{print $2; exit}')
check_contains "minimum OS is 13.0" "13.0" "$minos"

codesign --verify --deep ClaudeCodeNotifier.app 2>/dev/null; check "codesign verifies" 0 $?

plutil -lint ClaudeCodeNotifier.app/Contents/Info.plist >/dev/null; check "Info.plist valid" 0 $?
bundle_id=$(defaults read "$PWD/ClaudeCodeNotifier.app/Contents/Info.plist" CFBundleIdentifier)
check_contains "bundle id stable" "com.simantaturja.claude-code-notifier" "$bundle_id"

if [ "${ZCN_TEST_POST:-0}" = "1" ]; then
    echo "== live post (ZCN_TEST_POST=1) =="
    "$BIN" --title "claude-code-notifier test" --message "test suite" --open "$PWD" --verbose
    check "live notification post exits 0" 0 $?
fi

echo
echo "passed=$PASS failed=$FAIL"
[ "$FAIL" -eq 0 ]
