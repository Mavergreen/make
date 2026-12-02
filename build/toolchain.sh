# platform: host-agnostic
#   usage: . build/toolchain.sh; mk_toolchain x86_64|arm64
#          Exports CC, AR, RANLIB, MK_TARGET, SDKROOT and MACOSX_DEPLOYMENT_TARGET for one arch.
#          mk_clang22 exports CLANG22 and CLANG22_BIN for the pin: the installed compiler on 10.9,
#          Shipyard's verified Linux archive or cross pkg elsewhere. CC never reads the driver's .cfg:
#          target, Shipyard's pinned SDK and linker (lld) are all explicit.
#          mk_toolchain_can_build ARCH prints why and returns 1 when this host cannot build ARCH.
#          mk_build_root prints $MAVERICKS_BUILD_ROOT/make (default ${TMPDIR}/mm-build/make).
: "${MAVERICKS_ROOT:=$(cd "$(dirname "$0")/.." && pwd)}"
. "$MAVERICKS_ROOT/build/msc.sh"

mk_build_root() { _mbr="${TMPDIR:-/tmp}"; printf '%s/make\n' "${MAVERICKS_BUILD_ROOT:-${_mbr%/}/mm-build}"; }

mk_pin() { tr -d '[:space:]' < "$MAVERICKS_ROOT/components/$1/version"; }

mk_host_is_109() { [ "$(uname -s)" = Darwin ] && [ "$(uname -r | cut -d. -f1)" = 13 ]; }

mk_toolchain_can_build() {
  case "$(uname -s):$(uname -m)" in
    Darwin:*|Linux:x86_64) ;;
    *) echo "clang22 needs macOS or x86_64 Linux"; return 1 ;;
  esac
  case "${1:-}" in
    x86_64) return 0 ;;
    arm64)
      if mk_host_is_109; then
        echo "clang22 on Mac OS X 10.9 has no AArch64 backend, so arm64 builds on Linux or a modern Mac"; return 1
      fi
      return 0 ;;
    *) echo "unknown arch '${1:-}' (x86_64 or arm64)"; return 1 ;;
  esac
}

mk_installed_version() {
  awk '/<key>version<\/key>/ { getline; sub(/.*<string>/, ""); sub(/<\/string>.*/, ""); print; exit }' "$1/mavergreen.plist" 2>/dev/null
}

# platform: the Mach-O readers are host tools and do not need a target selected.
mk_clang22() {
  _mt_want="$(mk_pin clang22)"
  if mk_host_is_109; then
    CLANG22=/usr/local/mavergreen/clang22
    [ -x "$CLANG22/bin/clang" ] || {
      echo "mk_toolchain: no clang22 at $CLANG22; install clang22 $_mt_want" >&2; return 1; }
    _mt_have="$(mk_installed_version "$CLANG22")"
    [ "$_mt_have" = "$_mt_want" ] || {
      echo "mk_toolchain: the installed clang22 is ${_mt_have:-of unknown version}, but components/clang22/version pins $_mt_want; install clang22 $_mt_want or move the pin" >&2
      return 1; }
  elif [ "$(uname -s)" = Linux ]; then
    CLANG22="$(MAVERGREEN_CLANG22_CACHE="${MAVERGREEN_CLANG22_CACHE:-$HOME/.cache/mavergreen-clang22}" \
      sh "$SHIPYARD_SCRIPTS/fetch_clang22.sh" "$MAVERICKS_ROOT/components/clang22")" || return 1
  else
    CLANG22="$(sh "$SHIPYARD_SCRIPTS/fetch_clang22.sh" "$MAVERICKS_ROOT/components/clang22")" || return 1
  fi
  CLANG22_BIN="$CLANG22/bin"
  export CLANG22 CLANG22_BIN
}

mk_toolchain() {
  _mt_why="$(mk_toolchain_can_build "${1:-}")" || { echo "mk_toolchain: $_mt_why" >&2; return 1; }
  case "$1" in
    x86_64) MK_TARGET=x86_64-apple-macos10.9; MACOSX_DEPLOYMENT_TARGET=10.9 ;;
    arm64) MK_TARGET=arm64-apple-macos11.0; MACOSX_DEPLOYMENT_TARGET=11.0 ;;
  esac
  mk_clang22 || return 1
  if [ "$1" = arm64 ]; then
    SDKROOT="$(sh "$SHIPYARD_SCRIPTS/fetch_sdk.sh" --arch arm64)" || return 1
  else
    SDKROOT="$(sh "$SHIPYARD_SCRIPTS/fetch_sdk.sh")" || return 1
  fi
  case "$SDKROOT" in
    ''|*' '*|*'	'*) echo "mk_toolchain: the SDK path '$SDKROOT' is empty or has a space; CC carries it as one word" >&2; return 1 ;;
  esac
  CC="$CLANG22_BIN/clang --no-default-config --target=$MK_TARGET -isysroot $SDKROOT -fuse-ld=lld -Wno-unused-command-line-argument"
  AR="$CLANG22_BIN/llvm-ar"
  RANLIB="$CLANG22_BIN/llvm-ranlib"
  export MK_TARGET SDKROOT MACOSX_DEPLOYMENT_TARGET CC AR RANLIB
}
