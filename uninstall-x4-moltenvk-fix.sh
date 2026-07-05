#!/usr/bin/env bash
#
# uninstall-x4-moltenvk-fix.sh
# ----------------------------
# Reverts the patch by deleting the patched CrossOver copy. The original
# CrossOver in /Applications was never modified, so nothing else to do.

set -euo pipefail

DEST_APP="${DEST_APP:-$HOME/Applications/CrossOver.app}"
DEST_APP="${DEST_APP/#\~/$HOME}"

if [[ ! -e "$DEST_APP" ]]; then
  echo "Nothing to remove — no patched copy at: $DEST_APP"
  exit 0
fi

echo "This will delete the patched copy:"
echo "    $DEST_APP"
echo "(Your original CrossOver in /Applications is not affected.)"
read -r -p "Proceed? [y/N] " reply
case "$reply" in
  y|Y|yes|YES)
    rm -rf "$DEST_APP"
    echo "Removed. The fix has been uninstalled."
    ;;
  *)
    echo "Aborted. Nothing was changed."
    ;;
esac
