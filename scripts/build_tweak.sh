#!/usr/bin/env bash
# 通用 iOS tweak 构建脚本（支持 Linux clang+lld 交叉编译与 macOS Xcode）
# 用法: bash scripts/build_tweak.sh <tweak目录> <输出目录>
set -euo pipefail

if [ "$#" -lt 2 ]; then
  echo "usage: $0 <tweak_dir> <out_dir>" >&2
  exit 2
fi

TWEAK_DIR="$(cd "$1" && pwd)"
mkdir -p "$2"
OUT="$(cd "$2" && pwd)"

OVERRIDE_VERSION="${VERSION:-}"
VERSION=""
PKG_VERSION=""
EXTRA_SOURCES=()
# shellcheck disable=SC1090
source "$TWEAK_DIR/tweak.env"

: "${TWEAK_NAME:?tweak.env 缺少 TWEAK_NAME}"
: "${PKG_ID:?tweak.env 缺少 PKG_ID}"
: "${PKG_NAME:?tweak.env 缺少 PKG_NAME}"
: "${SRC:?tweak.env 缺少 SRC}"

DESC="${DESC:-$PKG_NAME}"
MAINTAINER="${MAINTAINER:-unknown}"
AUTHOR="${AUTHOR:-$MAINTAINER}"
MIN_IOS="${MIN_IOS:-15.0}"
KILL_APP="${KILL_APP:-}"
VERSION="${OVERRIDE_VERSION:-${PKG_VERSION:-${VERSION:-1.0.0}}}"
PKG_REPLACES="${PKG_REPLACES:-}"
PKG_CONFLICTS="${PKG_CONFLICTS:-}"
FILTER="${FILTER:-}"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

HOST_OS="$(uname -s)"
INSTALL_PATH="/Library/MobileSubstrate/DynamicLibraries/$TWEAK_NAME.dylib"

SOURCES=("$TWEAK_DIR/$SRC")
if (( ${#EXTRA_SOURCES[@]} )); then
  for file in "${EXTRA_SOURCES[@]}"; do
    SOURCES+=("$TWEAK_DIR/$file")
  done
fi

# Logos internal 保持原来的 Objective-C runtime 注入方式，无需链接 Substrate。
LOGOS_PL="${LOGOS_PL:-${THEOS:-$(dirname "$0")/../.tools}/logos/bin/logos.pl}"
for i in "${!SOURCES[@]}"; do
  src="${SOURCES[$i]}"
  case "$src" in
    *.x)
      [[ -f "$LOGOS_PL" ]] || { echo "Set LOGOS_PL to logos/bin/logos.pl" >&2; exit 1; }
      perl "$LOGOS_PL" "$src" > "$WORK/$i.m"
      SOURCES[$i]="$WORK/$i.m"
      ;;
  esac
done

if [ "$HOST_OS" = "Darwin" ]; then
  SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
  COMMON=(-iquote "$TWEAK_DIR" -isysroot "$SDK" -dynamiclib -fobjc-arc -fmodules -Oz
          -Wno-deprecated-declarations -Wno-unused-function
          -framework Foundation -framework UIKit -framework WebKit -framework UserNotifications)

  echo "[*] $TWEAK_NAME (macOS)  sdk=$SDK  ios>=$MIN_IOS"
  xcrun --sdk iphoneos clang -target "arm64-apple-ios$MIN_IOS" "${COMMON[@]}" \
      -install_name "$INSTALL_PATH" -o "$OUT/$TWEAK_NAME.dylib" "${SOURCES[@]}"

  strip -x "$OUT/$TWEAK_NAME.dylib" 2>/dev/null || true
  if command -v ldid >/dev/null 2>&1; then
    ldid -S "$OUT/$TWEAK_NAME.dylib"          # ad-hoc；codesign 会多约 19KB
  else
    codesign -s - --force --timestamp=none "$OUT/$TWEAK_NAME.dylib"
  fi
  DPKG_FLAGS=()
else
  SDK="${IOS_SDK:-${THEOS_SDK:-}}"
  if [ -z "$SDK" ] || [ ! -d "$SDK" ]; then
    echo "error: Linux cross-compile requires IOS_SDK (or THEOS_SDK) pointing to iPhoneOS*.sdk" >&2
    exit 1
  fi
  LDID_BIN="${LDID:-$(command -v ldid || true)}"
  if [ -z "$LDID_BIN" ] || [ ! -x "$LDID_BIN" ]; then
    echo "error: Linux cross-compile requires executable ldid (set LDID or install in PATH)" >&2
    exit 1
  fi
  COMMON=(-iquote "$TWEAK_DIR" -isysroot "$SDK" -dynamiclib -fuse-ld=lld -fobjc-arc -fmodules -Oz
          -Wno-deprecated-declarations -Wno-unused-function
          -framework Foundation -framework UIKit -framework WebKit -framework UserNotifications)

  echo "[*] $TWEAK_NAME (Linux)  sdk=$SDK  ios>=$MIN_IOS"
  clang -target "arm64-apple-ios$MIN_IOS" "${COMMON[@]}" \
      -install_name "$INSTALL_PATH" -o "$OUT/$TWEAK_NAME.dylib" "${SOURCES[@]}"

  if command -v llvm-strip >/dev/null 2>&1; then
    llvm-strip -x "$OUT/$TWEAK_NAME.dylib"
  fi
  "$LDID_BIN" -S "$OUT/$TWEAK_NAME.dylib"

  if command -v llvm-objdump >/dev/null 2>&1; then
    llvm-objdump --macho --private-header "$OUT/$TWEAK_NAME.dylib" | grep -q "ARM64"
    llvm-objdump --macho --all-headers "$OUT/$TWEAK_NAME.dylib" | grep -q "LC_CODE_SIGNATURE"
  fi
  DPKG_FLAGS=(--root-owner-group)
fi

makedeb() {
  local arch="$1" dest="$2"
  local d="$WORK/deb_$arch"
  rm -rf "$d"
  mkdir -p "$d/DEBIAN" "$d$dest"
  cp "$OUT/$TWEAK_NAME.dylib" "$d$dest/$TWEAK_NAME.dylib"
  chmod 755 "$d$dest/$TWEAK_NAME.dylib"
  if [ -n "$FILTER" ] && [ -f "$TWEAK_DIR/$FILTER" ]; then
    cp "$TWEAK_DIR/$FILTER" "$d$dest/$TWEAK_NAME.plist"
    chmod 644 "$d$dest/$TWEAK_NAME.plist"
  fi
  cat > "$d/DEBIAN/control" <<EOF
Package: $PKG_ID
Name: $PKG_NAME
Version: $VERSION
Architecture: $arch
Description: $DESC
Maintainer: $MAINTAINER
Author: $AUTHOR
Section: Tweaks
Depends: mobilesubstrate
EOF
  if [ -n "$PKG_REPLACES" ]; then echo "Replaces: $PKG_REPLACES" >> "$d/DEBIAN/control"; fi
  if [ -n "$PKG_CONFLICTS" ]; then echo "Conflicts: $PKG_CONFLICTS" >> "$d/DEBIAN/control"; fi
  if [ -n "$KILL_APP" ]; then
    printf '#!/bin/bash\nkillall -9 %s 2>/dev/null || true\nexit 0\n' "$KILL_APP" > "$d/DEBIAN/postinst"
    chmod 755 "$d/DEBIAN/postinst"
  fi
  dpkg-deb "${DPKG_FLAGS[@]}" -b "$d" "$OUT/${PKG_ID}_${arch}.deb" >/dev/null
  echo "[*] ${PKG_ID}_${arch}.deb"
}

makedeb iphoneos-arm    "/Library/MobileSubstrate/DynamicLibraries"
makedeb iphoneos-arm64  "/var/jb/Library/MobileSubstrate/DynamicLibraries"
makedeb iphoneos-arm64e "/Library/MobileSubstrate/DynamicLibraries"

echo "[*] done -> $OUT"
ls -l "$OUT"

# 按实际包版本附上验证项和回退链接，避免后续版本沿用旧说明。
if [[ -n "${GITHUB_STEP_SUMMARY:-}" && -f "$TWEAK_DIR/notes/$VERSION.md" ]]; then
  {
    printf '### %s %s\n\n' "$PKG_NAME" "$VERSION"
    cat "$TWEAK_DIR/notes/$VERSION.md"
  } >> "$GITHUB_STEP_SUMMARY"
fi
