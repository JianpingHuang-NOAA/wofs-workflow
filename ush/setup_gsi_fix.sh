#!/bin/bash
#
# Install version-controlled WoFS GSI/EnKF FIX resources.
#
# Usage:
#   setup_gsi_fix.sh DESTINATION
#

set -euo pipefail

die() {
    echo "[ERROR] $*" >&2
    exit 1
}

HOMEwofs="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"

SRC="$HOMEwofs/parm/gsi_enkf/fix"

[[ $# -eq 1 ]] || die "Usage: $0 DESTINATION"

DEST="$1"

FILES=(
    wofs_anavinfo.txt
    wofs_berror_stats
    wofs_convinfo.txt
    wofs_errtable
    wofs_obs_locinfo
    wofs_satbias_angle
    wofs_satbias_in
    wofs_satbias_pc
    wofs_satinfo
)

[[ -d "$SRC" ]] ||
    die "Missing source directory: $SRC"

[[ -s "$SRC/SHA256SUMS" ]] ||
    die "Missing source checksum manifest"

[[ -s "$SRC/SOURCE.txt" ]] ||
    die "Missing source provenance"

# Verify the source resources.
(
    cd "$SRC"
    sha256sum -c SHA256SUMS --quiet
)

# Never overwrite an existing installation.
[[ ! -e "$DEST" && ! -L "$DEST" ]] ||
    die "Destination already exists: $DEST"

PARENT="$(dirname "$DEST")"

mkdir -p "$PARENT"

TMP="$(mktemp -d "$PARENT/.GSI.XXXXXXXX")"

trap 'rm -rf -- "$TMP"' EXIT

for file in "${FILES[@]}"; do

    [[ -s "$SRC/$file" && ! -L "$SRC/$file" ]] ||
        die "Invalid source file: $file"

    install -m 644 "$SRC/$file" "$TMP/$file"

    echo "[PASS] Installed $file"

done

install -m 644 "$SRC/SHA256SUMS" "$TMP/SHA256SUMS"
install -m 644 "$SRC/SOURCE.txt" "$TMP/SOURCE.txt"

# Verify all installed resources before publication.
(
    cd "$TMP"
    sha256sum -c SHA256SUMS --quiet
)

chmod 2755 "$TMP"

mv -nT -- "$TMP" "$DEST"

[[ ! -e "$TMP" ]] ||
    die "GSI FIX publication failed"

trap - EXIT

echo "[PASS] GSI/EnKF FIX installation completed"
echo "Destination: $DEST"
