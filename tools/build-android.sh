#!/usr/bin/env bash
# Builds the Tsuki APK from this repo with Bone Native on Linux or macOS.
#
# Needs: blood 0.0.23 in PATH, a bone-native checkout (BONE_NATIVE), Android SDK
# (ANDROID_HOME), Android NDK (ANDROID_NDK_HOME or ANDROID_NDK_LATEST_HOME), Python 3,
# zip, Java keytool and apksigner. The result is copied to dist/Tsuki-<version>.apk.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
bone=${BONE_NATIVE:-}
if [ -z "$bone" ]; then
  if [ -d "$root/../bone-native" ]; then bone=$(cd "$root/../bone-native" && pwd); fi
fi
if [ -z "$bone" ] || [ ! -f "$bone/tools/names.py" ]; then
  echo "error: set BONE_NATIVE to a bone-native checkout" >&2
  exit 1
fi
if [ -z "${ANDROID_HOME:-}" ]; then
  echo "error: set ANDROID_HOME to the Android SDK" >&2
  exit 1
fi
export ANDROID_NDK_HOME=${ANDROID_NDK_HOME:-${ANDROID_NDK_LATEST_HOME:-}}
if [ -z "$ANDROID_NDK_HOME" ]; then
  echo "error: set ANDROID_NDK_HOME (or ANDROID_NDK_LATEST_HOME)" >&2
  exit 1
fi

read_plist() {
  python3 -c 'import plistlib,sys; p=plistlib.load(open(sys.argv[1],"rb")); print(p.get(sys.argv[2]) or p["CFBundleName"])' "$root/Info.plist" "$1"
}
app_id=$(read_plist CFBundleIdentifier)
app_name=$(read_plist CFBundleDisplayName)
version=$(read_plist CFBundleShortVersionString)
code=$(read_plist CFBundleVersion)

cd "$bone"
# Install the pure-Blood Android media bridge: the host hook and the MediaCodec/MediaMuxer worker.
cp "$root/platform/livedroid.blood.in" bone/livedroid.blood
cp "$root/platform/media.blood.in" bone/media.blood
# names.py copies the app to build/app and regenerates the Bone front doors.
python3 tools/names.py "$root"

# The app depends on its sibling core package. A workspace cannot nest two members,
# so the copied core lives beside build/app and the dependency points at it.
rm -rf build/core
mv build/app/core build/core
python3 - "$bone/build/app/package.blood" "$bone/bone/package.blood" <<'PY'
import pathlib, sys
app = pathlib.Path(sys.argv[1])
s = app.read_text("utf-8").replace('source: .Path { path: "core" }', 'source: .Path { path: "../core" }')
app.write_bytes(s.encode())
bone = pathlib.Path(sys.argv[2])
b = bone.read_text("utf-8")
if 'name: "core"' not in b:
    marker = 'version: "0.1.0"\n'
    idx = b.find(marker)
    if idx < 0:
        sys.exit("bone/package.blood: version not found")
    idx += len(marker)
    b = b[:idx] + '    deps: [\n        Dep { name: "core", source: .Path { path: "../build/core" } }\n    ]\n' + b[idx:]
    bone.write_bytes(b.encode())
PY
cat > workspace.blood <<'EOF'
Workspace { members: ["bone", "entry", "droid", "build/core", "build/app"] }
EOF
blood pkg lock

tools=$(ls -d "$ANDROID_HOME"/build-tools/* | sort -V | tail -1)
platform=$(ls -d "$ANDROID_HOME"/platforms/android-* | sort -V | tail -1)
base="$bone/build/android/Tsuki"
out="$base"
raw="$base.raw"
apk="$base.apk"
res="$out.res"
rm -rf "$out" "$raw" "$apk" "$res" "$out.res.zip"
mkdir -p "$out/lib/arm64-v8a"

# One pure-Blood shared library, built for size.
blood build droid --release --opt=z --lto=full --emit cdylib --target android-arm64 -o "$out/lib/arm64-v8a/libapp.so"

# classes.blood writes the few Java classes Android looks up, byte by byte; no Java source.
if ! command -v clang >/dev/null 2>&1; then
  export BLOOD_CC=${BLOOD_CC:-$(ls "$ANDROID_NDK_HOME"/toolchains/llvm/prebuilt/*/bin/clang | head -1)}
fi
blood run tools/classes.blood -- "$out/classes.dex"

# Manifest: package id, label, version and icon from this repo, then strip what the app does not use.
python3 - "$bone/tools/AndroidManifest.xml" "$out/AndroidManifest.xml" "$app_id" "$app_name" "$code" "$version" <<'PY'
import pathlib, sys
src, dst, app_id, app_name, code, version = sys.argv[1:]
t = pathlib.Path(src).read_text("utf-8")
t = t.replace("{id}", app_id).replace("{name}", app_name)
t = t.replace('android:versionCode="1" android:versionName="0.1"',
              f'android:versionCode="{code}" android:versionName="{version}"')
t = t.replace("<application ", '<application android:icon="@mipmap/icon" ', 1)
pathlib.Path(dst).write_bytes(t.encode())
PY
python3 tools/features.py android "$root/Info.plist" "$out/AndroidManifest.xml"
without() { sed -i "/<!-- $1/,/<!-- end of $1/d" "$out/AndroidManifest.xml"; }
without notes
without alarm
without either

# Icon resources.
mkdir -p "$res/mipmap-xxxhdpi"
cp "$root/icon-192.png" "$res/mipmap-xxxhdpi/icon.png"
"$tools/aapt2" compile --dir "$res" -o "$out.res.zip"
rm -rf "$res"

"$tools/aapt2" link "$out.res.zip" -I "$platform/android.jar" --manifest "$out/AndroidManifest.xml" -o "$raw"
(cd "$out" && zip -q0r "../Tsuki.raw" . -x AndroidManifest.xml)
rm -f "$out.res.zip"
"$tools/zipalign" -f -P 16 4 "$raw" "$apk"

key=${BONE_KEY:-$bone/build/android/debug.keystore}
if [ ! -f "$key" ]; then
  keytool -genkeypair -keystore "$key" -storepass android -keypass android -alias bone -dname CN=debug -keyalg RSA -validity 10000
fi
"$tools/apksigner" sign --ks "$key" --ks-pass "pass:${BONE_KEY_PASS:-android}" "$apk"
rm -f "$raw"

"$tools/zipalign" -c -P 16 4 "$apk"
"$tools/apksigner" verify "$apk"
mkdir -p "$root/dist"
cp "$apk" "$root/dist/Tsuki-$version.apk"
echo "built $root/dist/Tsuki-$version.apk"
ls -l "$root/dist/Tsuki-$version.apk"
