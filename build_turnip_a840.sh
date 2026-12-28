#!/usr/bin/env bash
# Strict, isolated build path for Adreno 840.
# Legacy non-A840 builds use build_turnip_legacy.sh.

set -Eeuo pipefail
IFS=$'\n\t'

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

WORK_ROOT="${WORK_ROOT:-$ROOT/turnip_workdir}"
MESA_SOURCE_DIR="${MESA_SOURCE_DIR:-$WORK_ROOT/mesa}"
ANDROID_NDK_ROOT="${ANDROID_NDK_ROOT:-$WORK_ROOT/android-ndk-r29}"
OUT_DIR="${A840_OUTPUT_DIR:-$WORK_ROOT/out}"
BUILD_DIR="${A840_BUILD_DIR:-$WORK_ROOT/build-a840v2-${A840_VARIANT:-unset}}"
STAGE_DIR="$WORK_ROOT/stage-a840v2-${A840_VARIANT:-unset}"

: "${A840_VARIANT:?A840_VARIANT must name a variant from patches/a840/rebased/manifest.json}"
: "${BUILD_VERSION:?BUILD_VERSION is required}"
: "${MESA_COMMIT:?MESA_COMMIT is required}"

[[ "$A840_VARIANT" =~ ^[a-z0-9][a-z0-9-]*$ ]] || {
    echo "[A840v2][FATAL] unsafe variant name" >&2
    exit 2
}

[[ "$BUILD_VERSION" =~ ^[A-Za-z0-9._-]+$ ]] || {
    echo "[A840v2][FATAL] unsafe build number" >&2
    exit 2
}

ANDROID_API="${ANDROID_API:-34}"
ANDROID_PLATFORM_SDK="${ANDROID_PLATFORM_SDK:-36}"
BUILD_JOBS="${BUILD_JOBS:-$(nproc)}"

NDK_PREBUILT="$ANDROID_NDK_ROOT/toolchains/llvm/prebuilt/linux-x86_64"
NDK_BIN="$NDK_PREBUILT/bin"
NDK_SYSROOT="$NDK_PREBUILT/sysroot"
TARGET_ZLIB_LIB_DIR="$NDK_SYSROOT/usr/lib/aarch64-linux-android/$ANDROID_API"
TARGET_ZLIB_SO="$TARGET_ZLIB_LIB_DIR/libz.so"
TARGET_ZLIB_PC_DIR="$WORK_ROOT/ndk-pkgconfig-aarch64"

fail() {
    echo "[A840v2][FATAL] $*" >&2
    exit 1
}

trap 'rc=$?; echo "[A840v2][ERROR] command failed at line ${LINENO} (exit ${rc})" >&2; exit "$rc"' ERR

[[ "$MESA_COMMIT" == "$(tr -d '[:space:]' < "$ROOT/mesa_hash.txt")" ]] \
    || fail "MESA_COMMIT does not match mesa_hash.txt"

[[ "$MESA_COMMIT" == "$(tr -d '[:space:]' < "$ROOT/MESA_SOURCE_COMMIT.txt")" ]] \
    || fail "MESA_COMMIT does not match MESA_SOURCE_COMMIT.txt"

[[ -d "$MESA_SOURCE_DIR/src/freedreno/vulkan" ]] \
    || fail "Mesa source is not extracted at $MESA_SOURCE_DIR"

[[ -x "$NDK_BIN/clang" && -x "$NDK_BIN/clang++" ]] \
    || fail "NDK r29 clang/clang++ not found under $ANDROID_NDK_ROOT"

[[ -f "$ANDROID_NDK_ROOT/source.properties" ]] \
    || fail "NDK source.properties is missing"

grep -q '^Pkg.Revision = 29[.]0[.]14206865$' \
    "$ANDROID_NDK_ROOT/source.properties" \
    || fail "NDK version mismatch; expected 29.0.14206865"

[[ -x "$NDK_BIN/llvm-ar" && \
   -x "$NDK_BIN/llvm-strip" && \
   -x "$NDK_BIN/llvm-readelf" && \
   -x "$NDK_BIN/ld.lld" ]] \
    || fail "NDK r29 LLVM tools are incomplete"

[[ -f "$NDK_SYSROOT/usr/include/zlib.h" ]] \
    || fail "NDK sysroot zlib.h is missing"

[[ -s "$TARGET_ZLIB_SO" ]] \
    || fail "NDK AArch64 API-$ANDROID_API libz.so is missing: $TARGET_ZLIB_SO"

TARGET_ZLIB_ELF_HEADER="$("$NDK_BIN/llvm-readelf" --file-header "$TARGET_ZLIB_SO")"
grep -q 'Class:.*ELF64' <<< "$TARGET_ZLIB_ELF_HEADER" \
    || fail "NDK libz.so is not ELF64"
grep -q 'Machine:.*AArch64' <<< "$TARGET_ZLIB_ELF_HEADER" \
    || fail "NDK libz.so is not AArch64"

[[ "$BUILD_JOBS" =~ ^[1-9][0-9]*$ ]] \
    || fail "BUILD_JOBS must be a positive integer"

(( BUILD_JOBS <= 16 )) \
    || fail "BUILD_JOBS over 16 is rejected to avoid accidental host overcommit"

[[ "$ANDROID_API" == "34" ]] \
    || fail "This pinned build uses Android native minimum API 34"

[[ "$ANDROID_PLATFORM_SDK" == "36" ]] \
    || fail "This pinned Mesa snapshot expects platform-sdk-version 36"

command -v meson >/dev/null 2>&1 || fail "meson is not installed"
command -v ninja >/dev/null 2>&1 || fail "ninja is not installed"
command -v patch >/dev/null 2>&1 || fail "GNU patch is not installed"
command -v python3 >/dev/null 2>&1 || fail "python3 is not installed"

mkdir -p "$OUT_DIR" "$WORK_ROOT"

rm -f "$OUT_DIR"/Mesa_Turnip_A840v2_"$A840_VARIANT"_Mesa*_Build"$BUILD_VERSION".zip
rm -f "$OUT_DIR"/Mesa_Turnip_A840v2_"$A840_VARIANT"_Mesa*_Build"$BUILD_VERSION".zip.manifest.json

rm -rf "$BUILD_DIR" "$STAGE_DIR"

mkdir -p "$BUILD_DIR" "$STAGE_DIR"

# Preserve one source tree per GitHub runner.
# The source archive must already be reconstructed and SHA-256 verified.

export A840V2_SAFE_PIPELINE=1
export A840_VARIANT

bash "$ROOT/patches/common/apply_common.sh" "$MESA_SOURCE_DIR"

PATCH_SHA="$(python3 - "$ROOT" "$A840_VARIANT" <<'PY'
import hashlib
import json
import pathlib
import sys

root = pathlib.Path(sys.argv[1])
variant = sys.argv[2]

manifest = json.loads(
    (root / "patches/a840/rebased/manifest.json").read_text()
)

entry = manifest["variants"][variant]
path = root / entry["patch"]

actual = hashlib.sha256(path.read_bytes()).hexdigest()

if actual != entry["sha256"]:
    raise SystemExit("manifest patch hash mismatch")

print(actual)
PY
)"

# Make Mesa build/cache identity specific to the source and patch set.

CACHE_FINGERPRINT="$(
    printf '%s:%s' "$MESA_COMMIT" "$PATCH_SHA" |
    sha256sum |
    cut -c1-10
)"

export MESA_GIT_SHA1_OVERRIDE="$CACHE_FINGERPRINT"

# Provide a target-specific zlib.pc. The Ubuntu runner's zlib.pc points at
# /usr/lib/x86_64-linux-gnu/libz.so and must never be used for this Android build.
mkdir -p "$TARGET_ZLIB_PC_DIR"
ZLIB_VERSION="$(awk -F'"' '/^[[:space:]]*#define[[:space:]]+ZLIB_VERSION[[:space:]]+"/ { print $2; exit }' \
    "$NDK_SYSROOT/usr/include/zlib.h")"
[[ -n "$ZLIB_VERSION" ]] || fail "Could not read ZLIB_VERSION from the NDK zlib.h"

cat > "$TARGET_ZLIB_PC_DIR/zlib.pc" <<EOF_ZLIB_PC
prefix=$NDK_SYSROOT
exec_prefix=\${prefix}
includedir=\${prefix}/usr/include
libdir=$TARGET_ZLIB_LIB_DIR

Name: zlib
Description: Android NDK AArch64 zlib (API $ANDROID_API)
Version: $ZLIB_VERSION
Libs: \${libdir}/libz.so
Cflags: -I\${includedir}
EOF_ZLIB_PC

TARGET_ZLIB_PKG_PROBE="$(PKG_CONFIG_PATH="$TARGET_ZLIB_PC_DIR" /usr/bin/pkg-config --cflags --libs zlib)"
echo "[A840v2] Target zlib pkg-config: $TARGET_ZLIB_PKG_PROBE"
grep -Fq "$TARGET_ZLIB_SO" <<< "$TARGET_ZLIB_PKG_PROBE" \
    || fail "pkg-config did not select the NDK AArch64 libz.so"
if grep -q '/usr/lib/x86_64-linux-gnu' <<< "$TARGET_ZLIB_PKG_PROBE"; then
    fail "Host x86_64 zlib leaked into the Android pkg-config probe"
fi

# Android AArch64 cross compilation file.

cat > "$WORK_ROOT/android-aarch64-a840.txt" <<EOF_CROSS
[binaries]
c = ['$NDK_BIN/clang', '--target=aarch64-linux-android$ANDROID_API', '--sysroot=$NDK_SYSROOT']
cpp = ['$NDK_BIN/clang++', '--target=aarch64-linux-android$ANDROID_API', '--sysroot=$NDK_SYSROOT', '-fno-exceptions', '-fno-unwind-tables', '-fno-asynchronous-unwind-tables', '--start-no-unused-arguments', '-static-libstdc++', '--end-no-unused-arguments']
ar = '$NDK_BIN/llvm-ar'
strip = '$NDK_BIN/llvm-strip'
c_ld = '$NDK_BIN/ld.lld'
cpp_ld = '$NDK_BIN/ld.lld'
pkg-config = ['/usr/bin/pkg-config']

[built-in options]
pkg_config_path = ['$TARGET_ZLIB_PC_DIR']

[host_machine]
system = 'android'
cpu_family = 'aarch64'
cpu = 'armv8'
endian = 'little'

[properties]
needs_exe_wrapper = true
EOF_CROSS

echo "[A840v2] Variant: $A840_VARIANT"
echo "[A840v2] Mesa source commit: $MESA_COMMIT"
echo "[A840v2] Patch SHA-256: $PATCH_SHA"
echo "[A840v2] Cache fingerprint: $CACHE_FINGERPRINT"
echo "[A840v2] Android API: $ANDROID_API"
echo "[A840v2] Build jobs: $BUILD_JOBS"
echo "[A840v2] ZSTD: explicitly disabled"
echo "[A840v2] SPIRV-Tools: explicitly disabled"
echo "[A840v2] ZLIB: NDK AArch64 API-$ANDROID_API ($ZLIB_VERSION)"
echo "[A840v2] ZLIB library: $TARGET_ZLIB_SO"
echo "[A840v2] ZLIB pkg-config: $TARGET_ZLIB_PC_DIR/zlib.pc"

# Configure Mesa.
# ZSTD and SPIRV-Tools are disabled to prevent optional host dependencies
# from being selected in the Android cross-build. ZLIB is intentionally kept
# enabled, but its pkg-config metadata now points directly to the NDK AArch64
# system stub instead of the Ubuntu host library.

PKG_CONFIG_PATH="$TARGET_ZLIB_PC_DIR" meson setup "$BUILD_DIR" "$MESA_SOURCE_DIR" \
    --cross-file "$WORK_ROOT/android-aarch64-a840.txt" \
    --prefix "$STAGE_DIR" \
    --libdir lib \
    --buildtype release \
    -Dstrip=false \
    -Db_lto=false \
    -Dplatforms=android \
    -Dplatform-sdk-version="$ANDROID_PLATFORM_SDK" \
    -Dandroid-stub=true \
    -Dandroid-libbacktrace=disabled \
    -Dgallium-drivers= \
    -Dvulkan-drivers=freedreno \
    -Dvulkan-beta=true \
    -Dfreedreno-kmds=kgsl \
    -Degl=disabled \
    -Dvideo-codecs= \
    -Dzstd=disabled \
    -Dspirv-tools=disabled \
    -Dzlib=enabled

# Verify the generated configuration before compiling anything.

if grep -q -- '-DHAVE_ZSTD' "$BUILD_DIR/build.ninja"; then
    fail "ZSTD is still enabled in the Android build configuration"
fi

if grep -q -- '-DHAVE_SPIRV_TOOLS' "$BUILD_DIR/build.ninja"; then
    fail "SPIRV-Tools is still enabled in the Android build configuration"
fi

if ! grep -q -- '-DHAVE_ZLIB' "$BUILD_DIR/build.ninja"; then
    fail "ZLIB is not enabled; refusing to build without compression"
fi

if ! grep -q -- '-DHAVE_COMPRESSION' "$BUILD_DIR/build.ninja"; then
    fail "Mesa compression support is missing"
fi

python3 - "$BUILD_DIR" "$TARGET_ZLIB_SO" <<'PY_ZLIB_CHECK'
import json
import subprocess
import sys

build_dir, expected_zlib = sys.argv[1:]
raw = subprocess.check_output(
    ["meson", "introspect", "--dependencies", build_dir], text=True
)
deps = json.loads(raw)
zlib_deps = [d for d in deps if str(d.get("name", "")).lower() == "zlib"]
if not zlib_deps:
    raise SystemExit("[A840v2][FATAL] Meson introspection did not report a zlib dependency")

args = []
for dep in zlib_deps:
    args.extend(dep.get("link_args") or [])
    args.extend(dep.get("compile_args") or [])
resolved = " ".join(str(arg) for arg in args)
if expected_zlib not in resolved:
    raise SystemExit(
        "[A840v2][FATAL] Mesa did not resolve zlib to the expected NDK library. "
        f"Expected {expected_zlib}; got: {resolved}"
    )
if "/usr/lib/x86_64-linux-gnu" in resolved:
    raise SystemExit("[A840v2][FATAL] Host x86_64 library leaked into Mesa zlib dependency")
print(f"[A840v2] Meson zlib dependency verified: {expected_zlib}")
PY_ZLIB_CHECK

echo "[A840v2] Feature configuration verified:"
echo "[A840v2] HAVE_ZSTD: absent"
echo "[A840v2] HAVE_SPIRV_TOOLS: absent"
echo "[A840v2] HAVE_ZLIB: present (NDK AArch64 library verified)"
echo "[A840v2] HAVE_COMPRESSION: present"

# Compile and install.

ninja -C "$BUILD_DIR" -j "$BUILD_JOBS" install

UNSTRIPPED="$STAGE_DIR/lib/libvulkan_freedreno.so"

[[ -s "$UNSTRIPPED" ]] \
    || fail "Mesa install completed without libvulkan_freedreno.so"

# Validate architecture and ELF output.

ELF_HEADER="$("$NDK_BIN/llvm-readelf" --file-header "$UNSTRIPPED")"

grep -q 'Class:.*ELF64' <<< "$ELF_HEADER" \
    || fail "Driver is not ELF64"

grep -q 'Machine:.*AArch64' <<< "$ELF_HEADER" \
    || fail "Driver is not AArch64"

# Package the driver and its verification manifest.

python3 "$ROOT/scripts/package_a840_driver.py" \
    --mesa-dir "$MESA_SOURCE_DIR" \
    --unstripped "$UNSTRIPPED" \
    --ndk-readelf "$NDK_BIN/llvm-readelf" \
    --ndk-strip "$NDK_BIN/llvm-strip" \
    --output-dir "$OUT_DIR" \
    --variant "$A840_VARIANT" \
    --build-number "$BUILD_VERSION" \
    --mesa-commit "$MESA_COMMIT" \
    --source-sha256 "$(sha256sum "$ROOT/mesa-source.tar.gz" | awk '{print $1}')" \
    --patch-sha256 "$PATCH_SHA" \
    --cache-fingerprint "$CACHE_FINGERPRINT" \
    --ndk-version "29.0.14206865" \
    --ndk-sha1 "$(awk '{print $1}' "$ROOT/NDK_R29_SHA1.txt")" \
    --android-api "$ANDROID_API" \
    --platform-sdk "$ANDROID_PLATFORM_SDK"

echo "[A840v2] Build and package validation completed."
echo "[A840v2] Artifacts in: $OUT_DIR"
