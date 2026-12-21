#!/usr/bin/env bash
set -euo pipefail
expected=6d9c6b7575a9857cc8376ad981c6b675823a3195
out="$PWD/codemagic-out"
mkdir -p "$out/attachments"
scratch=$(mktemp -d "${TMPDIR:-/tmp}/ina14-ios-tap.XXXXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
git merge-base --is-ancestor "$expected" HEAD
[ "${CM_BRANCH:-}" = tmp/ios-tap-859-44fe ]
changes=$(git diff --name-only "$expected" HEAD | LC_ALL=C sort)
expected_changes=$(printf '%s\n' codemagic.yaml 'ios/Infinitary/InfinitaryUITests/PhoneJourney+FeedbackPreviewProof.swift' scripts/codemagic-ios-tap-proof.sh scripts/phone-test-plan.ts tests/helpers/phoneHome.ts | LC_ALL=C sort)
[ "$changes" = "$expected_changes" ]
{
  printf 'Reviewed app source: %s\nTest-only commit: %s\n' "$expected" "$(git rev-parse HEAD)"
  sw_vers
  xcodebuild -version
  node --version
} > "$out/toolchain.txt"
cat "$out/toolchain.txt"
grep -Fx 'Xcode 27.1' "$out/toolchain.txt" >/dev/null
[ "$(node -p 'process.versions.node')" = 24.24.0 ]
xcrun simctl list -j > "$scratch/simulators.json"
node --input-type=module - "$scratch/simulators.json" <<'NODE' | tee -a "$out/toolchain.txt"
import {readFileSync, writeFileSync} from 'node:fs';
const catalog = JSON.parse(readFileSync(process.argv[2], 'utf8'));
const file = 'scripts/phone-pin.json';
const pin = JSON.parse(readFileSync(file, 'utf8'));
const {name,ios,iosBuild} = pin.devices.iphone;
const runtime = catalog.runtimes.find(r => r.isAvailable && r.identifier.includes('.iOS-') && r.version === ios && r.buildversion === iosBuild);
if (!runtime) throw new Error(`Codemagic does not have the pinned iOS ${ios} runtime ${iosBuild}`);
const supported = new Set((runtime.supportedDeviceTypes ?? []).map(d => d.identifier));
const fits = name => catalog.devicetypes.some(d => d.name === name && supported.has(d.identifier));
const chosen = [name, 'iPhone 18 Pro', 'iPhone 17'].find(fits);
if (!chosen) throw new Error('The installed pinned runtime has no allowed iPhone simulator type');
console.log(`iOS runtime: ${runtime.version} build ${runtime.buildversion}`);
console.log(`Simulator device: ${chosen}${chosen === name ? ' (exact pin)' : ` (fallback; reviewed pin is ${name})`}`);
if (chosen !== name) {
  // This runner-only input selects a supported simulator; the reviewed app never reads it.
  pin.devices.iphone.name = chosen;
  writeFileSync(file, JSON.stringify(pin, null, 2)+'\n');
}
NODE
corepack enable
pnpm_version=$(pnpm -v)
[ "$pnpm_version" = 11.1.2 ]
printf 'pnpm %s\n' "$pnpm_version" | tee -a "$out/toolchain.txt"
export CI=true
pnpm install --frozen-lockfile --ignore-scripts
node scripts/apply-skipped-patches.ts
node scripts/generate-messages.ts --compiled
export INFINITARY_FEEDBACK_FIXTURE_VERSION=$(node -p 'require("./package.json").version')
status=0
node scripts/test-phone.ts --plan '[{"device":"iphone","part":"ios-tap","round":1}]' --skip-package-tests --simulators 1 --evidence "$scratch/evidence" 2>&1 | tee "$out/ios-tap.log" || status=$?
result=$(find "$scratch/evidence" -type d -name phone.xcresult -print -quit)
if [ -n "$result" ]; then
  xcrun xcresulttool export attachments --path "$result" --output-path "$out/attachments" || { [ "$status" -ne 0 ] || status=1; }
fi
if [ "$status" -eq 0 ]; then
  test -s "$out/attachments/manifest.json"
  test -n "$(find "$out/attachments" -name '*.png' -print -quit)"
fi
exit "$status"
