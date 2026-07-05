#!/usr/bin/env bash
#
# apply-x4-moltenvk-fix.sh
# ------------------------
# One-shot patcher that lets *X4: Foundations* launch under CrossOver on macOS.
#
# THE PROBLEM
#   X4 aborts on startup with "Couldn't select a compatible vulkan device".
#   The engine requires the Vulkan feature `VkPhysicalDeviceFeatures.logicOp`.
#   That feature is ONLY reported by MoltenVK builds compiled with
#   `MVK_USE_METAL_PRIVATE_API=1`. CrossOver ships a MoltenVK that does not
#   advertise it, so the device gets rejected.
#
# THE FIX
#   Swap CrossOver's bundled `libMoltenVK.dylib` for the official KhronosGroup
#   "private API" build (MoltenVK-macos-privateapi.tar). Because editing the
#   dylib breaks CrossOver's code signature and trips Gatekeeper, we also have
#   to (a) strip the quarantine flag from EVERY item in the bundle — including
#   symbolic links — and (b) re-sign the whole app ad-hoc.
#
# SAFETY
#   The original CrossOver in /Applications is NEVER touched. We work on a
#   COPY placed in ~/Applications and you launch X4 from that copy. To undo,
#   just delete the copy (or run uninstall-x4-moltenvk-fix.sh).
#
# USAGE
#   ./apply-x4-moltenvk-fix.sh                 # download + patch, default paths
#   FORCE=1 ./apply-x4-moltenvk-fix.sh         # overwrite an existing copy in place
#   MVK_LOCAL=/path/to/thing ./apply-...       # use a local .tar or .dylib instead of downloading
#   MVK_VERSION=v1.4.1 ./apply-...             # pin a different MoltenVK release tag
#   SRC_APP=/Applications/CrossOver.app DEST_APP=~/Applications/CrossOver.app ./apply-...
#
# Requires: macOS, CrossOver installed, and the standard command line tools
# (curl, tar, ditto, codesign, xattr) that ship with macOS / Xcode CLT.

set -euo pipefail

# ---------------------------------------------------------------------------
# Configuration (all overridable via environment variables)
# ---------------------------------------------------------------------------

# MoltenVK release tag to fetch. v1.4.1 is the known-good version for X4.
MVK_VERSION="${MVK_VERSION:-v1.4.1}"

# Direct download URL for the private-API macOS build. Derived from the tag
# unless the caller overrides it explicitly.
MVK_URL="${MVK_URL:-https://github.com/KhronosGroup/MoltenVK/releases/download/${MVK_VERSION}/MoltenVK-macos-privateapi.tar}"

# Optional: path to an already-downloaded artifact. May be either the
# MoltenVK-macos-privateapi.tar archive OR a bare libMoltenVK.dylib.
MVK_LOCAL="${MVK_LOCAL:-}"

# Source app (kept pristine) and the patched copy we actually run.
SRC_APP="${SRC_APP:-/Applications/CrossOver.app}"
DEST_APP="${DEST_APP:-$HOME/Applications/CrossOver.app}"

# Relative path of the Vulkan driver inside a CrossOver bundle.
DYLIB_REL="Contents/SharedSupport/CrossOver/lib64/libMoltenVK.dylib"

# When DEST_APP already exists: FORCE=1 removes it, otherwise it is moved aside
# to a timestamped backup so nothing is ever lost.
FORCE="${FORCE:-0}"

# ---------------------------------------------------------------------------
# Pretty logging
# ---------------------------------------------------------------------------
if [[ -t 1 ]]; then
  BOLD=$'\033[1m'; DIM=$'\033[2m'; RED=$'\033[31m'; GRN=$'\033[32m'; YEL=$'\033[33m'; BLU=$'\033[34m'; RST=$'\033[0m'
else
  BOLD=""; DIM=""; RED=""; GRN=""; YEL=""; BLU=""; RST=""
fi
step() { printf "%s==>%s %s\n" "$BLU$BOLD" "$RST" "$*"; }
info() { printf "    %s\n" "$*"; }
ok()   { printf "%s ok %s %s\n" "$GRN$BOLD" "$RST" "$*"; }
warn() { printf "%swarn%s %s\n" "$YEL$BOLD" "$RST" "$*" >&2; }
die()  { printf "%sfail%s %s\n" "$RED$BOLD" "$RST" "$*" >&2; exit 1; }

# Working directory for downloads/extraction; always cleaned up on exit.
TMPDIR_WORK="$(mktemp -d "${TMPDIR:-/tmp}/x4mvk.XXXXXX")"
cleanup() { rm -rf "$TMPDIR_WORK"; }
trap cleanup EXIT

# ---------------------------------------------------------------------------
# 0. Preflight checks
# ---------------------------------------------------------------------------
step "Preflight checks"
[[ "$(uname)" == "Darwin" ]] || die "This script only runs on macOS."
info "macOS $(sw_vers -productVersion 2>/dev/null || echo '?') on $(uname -m)"

for tool in curl tar ditto codesign xattr; do
  command -v "$tool" >/dev/null 2>&1 || die "Required tool not found: $tool (install the Xcode Command Line Tools with: xcode-select --install)"
done

# Expand a possible leading ~ in caller-supplied paths.
SRC_APP="${SRC_APP/#\~/$HOME}"
DEST_APP="${DEST_APP/#\~/$HOME}"

[[ -d "$SRC_APP" ]] || die "CrossOver not found at: $SRC_APP  (set SRC_APP=... if it lives elsewhere)"
[[ -f "$SRC_APP/$DYLIB_REL" ]] || die "Bundled MoltenVK not found at: $SRC_APP/$DYLIB_REL — is this really a CrossOver bundle?"
info "Source CrossOver: $SRC_APP"
info "Patched copy:     $DEST_APP"
ok "Environment looks good"

# ---------------------------------------------------------------------------
# 1. Obtain the private-API libMoltenVK.dylib
# ---------------------------------------------------------------------------
step "Obtaining the private-API MoltenVK $MVK_VERSION"
NEW_DYLIB=""

# Small helper: given a .tar archive, extract just the macOS dynamic dylib.
extract_dylib_from_tar() {
  local tarball="$1" dest="$2"
  local inner
  inner="$(tar -tf "$tarball" 2>/dev/null | grep -E 'dynamic/dylib/macOS/libMoltenVK\.dylib$' | head -1 || true)"
  [[ -n "$inner" ]] || die "Archive does not contain dynamic/dylib/macOS/libMoltenVK.dylib — wrong file?"
  tar -xf "$tarball" -C "$dest" "$inner"
  printf '%s/%s' "$dest" "$inner"
}

if [[ -n "$MVK_LOCAL" ]]; then
  MVK_LOCAL="${MVK_LOCAL/#\~/$HOME}"
  [[ -e "$MVK_LOCAL" ]] || die "MVK_LOCAL points to a missing file: $MVK_LOCAL"
  if tar -tf "$MVK_LOCAL" >/dev/null 2>&1; then
    info "Using local archive: $MVK_LOCAL"
    NEW_DYLIB="$(extract_dylib_from_tar "$MVK_LOCAL" "$TMPDIR_WORK")"
  else
    info "Using local dylib: $MVK_LOCAL"
    cp "$MVK_LOCAL" "$TMPDIR_WORK/libMoltenVK.dylib"
    NEW_DYLIB="$TMPDIR_WORK/libMoltenVK.dylib"
  fi
else
  info "Downloading $MVK_URL"
  curl -fL --progress-bar -o "$TMPDIR_WORK/mvk.tar" "$MVK_URL" \
    || die "Download failed. Check your connection, or pass MVK_LOCAL=/path/to/MoltenVK-macos-privateapi.tar"
  NEW_DYLIB="$(extract_dylib_from_tar "$TMPDIR_WORK/mvk.tar" "$TMPDIR_WORK")"
fi

# Sanity check: it must be a Mach-O dynamic library.
file "$NEW_DYLIB" | grep -qi 'Mach-O' || die "Extracted file is not a Mach-O library: $NEW_DYLIB"
MVK_VER_STR="$(strings "$NEW_DYLIB" 2>/dev/null | grep -m1 -oE 'MoltenVK version [0-9.]+' || true)"
ok "Got replacement driver ${MVK_VER_STR:+($MVK_VER_STR) }[$(du -h "$NEW_DYLIB" | cut -f1)]"

# ---------------------------------------------------------------------------
# 2. Make a fresh, isolated copy of CrossOver
# ---------------------------------------------------------------------------
step "Copying CrossOver to an isolated location"
mkdir -p "$(dirname "$DEST_APP")"

if [[ -e "$DEST_APP" ]]; then
  if [[ "$FORCE" == "1" ]]; then
    warn "Removing existing copy (FORCE=1): $DEST_APP"
    rm -rf "$DEST_APP"
  else
    BAK="${DEST_APP}.bak.$(date +%Y%m%d-%H%M%S)"
    warn "A copy already exists; moving it aside to: $BAK  (set FORCE=1 to overwrite instead)"
    mv "$DEST_APP" "$BAK"
  fi
fi

# `ditto` preserves resource forks, symlinks and permissions faithfully.
info "ditto \"$SRC_APP\" -> \"$DEST_APP\" (this copies several GB, please wait) ..."
ditto "$SRC_APP" "$DEST_APP"
ok "Copy created"

# ---------------------------------------------------------------------------
# 3. Swap in the new driver (keeping a per-copy backup of the old one)
# ---------------------------------------------------------------------------
step "Replacing the Vulkan driver"
TARGET_DYLIB="$DEST_APP/$DYLIB_REL"
cp "$TARGET_DYLIB" "${TARGET_DYLIB}.crossover-orig"
info "Original driver backed up to: ${TARGET_DYLIB}.crossover-orig"
cp "$NEW_DYLIB" "$TARGET_DYLIB"
chmod 0755 "$TARGET_DYLIB"
ok "Driver replaced"

# ---------------------------------------------------------------------------
# 4. Ad-hoc sign the new dylib
# ---------------------------------------------------------------------------
step "Ad-hoc signing the new driver"
codesign --force --sign - "$TARGET_DYLIB"
ok "Driver signed"

# ---------------------------------------------------------------------------
# 5. Strip quarantine from the WHOLE bundle — symlinks included
# ---------------------------------------------------------------------------
# The freshly downloaded dylib carries com.apple.quarantine, which makes
# Gatekeeper declare the whole app "damaged". `-r` recurses the tree and the
# crucial `-s` makes xattr act on symbolic links THEMSELVES rather than
# following them (a plain `xattr -d` would chase the link into the void and
# leave the flag on the link untouched — this was the subtle part).
step "Removing quarantine flags (recursive, symlink-aware)"
xattr -r -s -d com.apple.quarantine "$DEST_APP" 2>/dev/null || true
REMAINING="$(xattr -r -s "$DEST_APP" 2>/dev/null | grep -c 'com.apple.quarantine' || true)"
if [[ "${REMAINING:-0}" -gt 0 ]]; then
  warn "$REMAINING quarantine flag(s) still present — continuing anyway"
else
  ok "Quarantine flags cleared"
fi

# ---------------------------------------------------------------------------
# 6. Re-sign the entire bundle ad-hoc
# ---------------------------------------------------------------------------
step "Re-signing the CrossOver bundle (ad-hoc)"
codesign --force --deep --preserve-metadata=entitlements --sign - "$DEST_APP"
codesign --verify --deep "$DEST_APP" 2>/dev/null && ok "Signature verifies" || warn "codesign --verify reported issues (usually harmless for ad-hoc apps)"

# ---------------------------------------------------------------------------
# Done
# ---------------------------------------------------------------------------
echo
ok "${BOLD}Patch complete.${RST}"
cat <<EOF

${BOLD}Launch X4 from the patched copy:${RST}
    open "$DEST_APP"

Then start X4: Foundations from inside that CrossOver window as usual.
IMPORTANT: always use the copy at
    $DEST_APP
NOT the original in /Applications (which is deliberately left untouched).

After a future CrossOver update, simply run this script again.
To undo everything, delete the copy or run: ./uninstall-x4-moltenvk-fix.sh
EOF
