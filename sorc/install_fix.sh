#!/usr/bin/env bash
#
# Centralized FIX installation for WoFS v1.0.
#
# Usage:
#   export WPS_STATIC_SOURCE=/path/to/static/WPS
#   ./sorc/install_fix.sh
#
# Existing FIX datasets are verified, not overwritten.

set -euo pipefail

die() {
    echo "[ERROR] $*" >&2
    exit 1
}

# Resolve repository root.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"

export HOMEwofs="$(cd "$SCRIPT_DIR/.." && pwd -P)"

FIX_ROOT="$HOMEwofs/fix"

# Usage.
if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    cat <<EOF
Usage: $0

Optional source environment variables:

  WPS_STATIC_SOURCE
      WPS static geographical data directory.

  CRTM_BASELINE_SOURCE
      Source directory containing CRTM 2.2.3 coefficients.

  CRTM_ABI_SOURCE
      Source directory containing GOES-16/17/18/19
      ABI SpcCoeff and TauCoeff binary files.

Source directories are required only when the corresponding
FIX dataset has not already been installed and verified.

Existing valid FIX files are preserved.
EOF
    exit 0
fi

[[ $# -eq 0 ]] || die "Unexpected arguments"

# Required installation scripts.
for script in \
    ush/setup_upp_fix.sh \
    ush/setup_wps_fix.sh \
    ush/setup_wrf_fix.sh \
    ush/setup_gsi_fix.sh \
    sorc/install_cartopy_data.sh
do
    [[ -s "$HOMEwofs/$script" ]] ||
        die "Missing installation script: $script"
done

# Use the repository-local Python environment.
export WOFS_PYTHON="$HOMEwofs/python_env/bin/python3"
export PYTHONNOUSERSITE=1

unset PYTHONPATH PYTHONHOME

[[ -x "$WOFS_PYTHON" ]] ||
    die "Install the WoFS Python environment first"

# Require external WPS static data for a new WPS installation.
if [[ ! -e "$FIX_ROOT/WPS" ]]; then

    : "${WPS_STATIC_SOURCE:?WPS_STATIC_SOURCE must be specified}"

    [[ -d "$WPS_STATIC_SOURCE" ]] ||
        die "Missing WPS static directory: $WPS_STATIC_SOURCE"

    export WPS_STATIC_SOURCE="$(cd "$WPS_STATIC_SOURCE" && pwd -P)"

fi

# Do not install into a linked FIX root.
[[ ! -L "$FIX_ROOT" ]] ||
    die "FIX root must not be a symbolic link"

mkdir -p "$FIX_ROOT"

# Prevent simultaneous FIX installations.
exec 9>"$FIX_ROOT/.install_fix.lock"
flock -n 9 || die "Another FIX installation is running"

echo "=================================================="
echo "WoFS centralized FIX installation"
echo "=================================================="
echo "Repository : $HOMEwofs"
echo "FIX root   : $FIX_ROOT"
echo "Python     : $WOFS_PYTHON"
echo "WPS source : ${WPS_STATIC_SOURCE:-Existing installation}"
echo "=================================================="

# Verify installed files using a checksum manifest.
verify_fix() {

    local dest="$1"
    local manifest="$2"

    [[ -d "$dest" && ! -L "$dest" ]] ||
        die "Invalid FIX directory: $dest"

    [[ -s "$manifest" ]] ||
        die "Missing checksum manifest: $manifest"

    (
        cd "$dest"
        sha256sum -c "$manifest" --quiet
    )

    echo "[PASS] Verified $dest"
}

# Install or verify one FIX component.
install_component() {

    local name="$1"
    local script="$2"
    local manifest="$3"

    local dest="$FIX_ROOT/$name"

    echo
    echo "===== $name FIX ====="

    if [[ -L "$dest" ]]; then

        die "FIX component must not be a symbolic link: $dest"

    elif [[ -e "$dest" ]]; then

        echo "[INFO] Existing installation; verifying"

    else

        bash "$HOMEwofs/$script" "$dest"

    fi

    verify_fix "$dest" "$manifest"
}

# 1. UPP FIX.
install_component \
    UPP \
    ush/setup_upp_fix.sh \
    "$HOMEwofs/parm/upp/upp_fix.sha256"

# 2. WPS FIX.
install_component \
    WPS \
    ush/setup_wps_fix.sh \
    "$HOMEwofs/parm/wps/wps_fix.sha256"

# Verify WPS symbolic links.
(
    cd "$FIX_ROOT/WPS"

    find . -maxdepth 1 -type l \
        -printf '%f\t%l\n' |
        LC_ALL=C sort |
        cmp - "$HOMEwofs/parm/wps/wps_fix.links"

    [[ "$(find . -xtype l | wc -l)" -eq 0 ]] ||
        die "Broken WPS symbolic links detected"
)

echo "[PASS] WPS symbolic links verified"

# Install WoFS-specific WPS configuration tables.
install_wofs_wps_tables() {

    local src="$HOMEwofs/parm/wps/tables"
    local dest="$FIX_ROOT/WPS/WOFS"
    local tmp
    local file

    local tables=(
        GEOGRID.TBL
        METGRID.TBL
        Vtable.WoFS.BCs
        Vtable.WoFS.ICs
    )

    echo
    echo "===== WoFS WPS configuration tables ====="

    for file in "${tables[@]}"; do

        [[ -s "$src/$file" ]] ||
            die "Missing WPS configuration table: $src/$file"

    done

    [[ ! -L "$dest" ]] ||
        die "WPS table directory must not be a symbolic link"

    if [[ ! -e "$dest" ]]; then

        tmp="$(mktemp -d "$FIX_ROOT/WPS/.WOFS.XXXXXXXX")"

        trap 'rm -rf -- "$tmp"' EXIT

        for file in "${tables[@]}"; do

            cp -p "$src/$file" "$tmp/$file"

            cmp -s "$src/$file" "$tmp/$file" ||
                die "WPS table installation failed: $file"

        done

        chmod 2755 "$tmp"

        mv -nT -- "$tmp" "$dest"

        [[ ! -e "$tmp" ]] ||
            die "WoFS WPS table installation failed"

        trap - EXIT

    else

        echo "[INFO] Existing WoFS WPS tables; verifying"

    fi

    [[ -d "$dest" ]] ||
        die "Invalid WPS table directory: $dest"

    for file in "${tables[@]}"; do

        [[ -f "$dest/$file" && ! -L "$dest/$file" ]] ||
            die "Invalid installed WPS table: $dest/$file"

        cmp -s "$src/$file" "$dest/$file" ||
            die "WPS table differs from repository: $file"

        echo "[PASS] $file"

    done

    echo "[PASS] WoFS WPS configuration tables verified"
}

install_wofs_wps_tables


# 3. WRF FIX.
install_component \
    WRF \
    ush/setup_wrf_fix.sh \
    "$HOMEwofs/parm/bc_prep/wrf_fix.sha256"

# 4. Cartopy FIX.
echo
echo "===== Cartopy FIX ====="

CARTOPY_DEST="$FIX_ROOT/cartopy"
CARTOPY_MANIFEST="$HOMEwofs/parm/cartopy/cartopy_fix.sha256"

[[ ! -L "$CARTOPY_DEST" ]] ||
    die "Cartopy FIX must not be a symbolic link"

[[ -s "$CARTOPY_MANIFEST" ]] ||
    die "Missing Cartopy checksum manifest"

if [[ ! -e "$CARTOPY_DEST" ]]; then

    CARTOPY_TMP="$(mktemp -d "$FIX_ROOT/.cartopy.XXXXXXXX")"

    trap 'rm -rf -- "$CARTOPY_TMP"' EXIT

    bash "$HOMEwofs/sorc/install_cartopy_data.sh" \
        "$CARTOPY_TMP"

    verify_fix "$CARTOPY_TMP" "$CARTOPY_MANIFEST"

    chmod 2755 "$CARTOPY_TMP"

    mv -nT -- "$CARTOPY_TMP" "$CARTOPY_DEST"

    [[ ! -e "$CARTOPY_TMP" ]] ||
        die "Cartopy FIX installation failed"

    trap - EXIT

else

    echo "[INFO] Existing Cartopy installation; verifying"

fi

verify_fix "$CARTOPY_DEST" "$CARTOPY_MANIFEST"

# 5. GSI/EnKF FIX.
install_component \
    GSI \
    ush/setup_gsi_fix.sh \
    "$HOMEwofs/parm/gsi_enkf/fix/SHA256SUMS"


# DA_FIX_INTEGRATION_V1

#=======================================================================
# 6. GSI auxiliary FIX
#=======================================================================

install_gsi_aux_fix() (

    echo
    echo "===== GSI auxiliary FIX ====="

    local src="$HOMEwofs/sorc/GSI"
    local dest="$FIX_ROOT/GSI"

    local revision="b019aa4a3f32bef447a3826c08245103f44f8745"

    local file
    local target
    local tmp

    local files=(
        global_ozinfo.txt
        global_pcpinfo.txt
    )

    [[ -d "$dest" && ! -L "$dest" ]] ||
        die "Invalid GSI FIX directory: $dest"

    [[ "$(git -C "$src" rev-parse HEAD)" == "$revision" ]] ||
        die "Unexpected GSI external source revision"

    tmp="$(mktemp -d "$dest/.aux_fix.XXXXXXXX")"

    trap 'rm -rf -- "$tmp"' EXIT

    # Extract auxiliary FIX directly from the pinned Git revision.
    # Do not use potentially modified working-tree files.

    for file in "${files[@]}"; do

        git -C "$src" show \
            "${revision}:fix/${file}" \
            > "$tmp/wofs_${file}"

        [[ -s "$tmp/wofs_${file}" ]] ||
            die "Empty auxiliary FIX: $file"

        target="$dest/wofs_${file}"

        if [[ -e "$target" || -L "$target" ]]; then

            [[ -f "$target" && ! -L "$target" ]] ||
                die "Invalid existing auxiliary FIX: $target"

            cmp -s "$tmp/wofs_${file}" "$target" ||
                die "Conflicting auxiliary FIX: $target"

        fi

    done

    # Generate the expected checksum manifest from pinned sources.

    (
        cd "$tmp"

        sha256sum \
            wofs_global_ozinfo.txt \
            wofs_global_pcpinfo.txt

    ) > "$tmp/AUX_SHA256SUMS"

    # Preserve and verify existing checksum metadata.

    if [[ -e "$dest/AUX_SHA256SUMS" ||
          -L "$dest/AUX_SHA256SUMS" ]]; then

        [[ -f "$dest/AUX_SHA256SUMS" &&
           ! -L "$dest/AUX_SHA256SUMS" ]] ||
            die "Invalid GSI auxiliary checksum manifest"

        cmp -s \
            "$tmp/AUX_SHA256SUMS" \
            "$dest/AUX_SHA256SUMS" ||
            die "GSI auxiliary checksum manifest differs"

    fi

    # Install only missing files.

    for file in "${files[@]}"; do

        target="$dest/wofs_${file}"

        if [[ ! -e "$target" ]]; then

            chmod 644 "$tmp/wofs_${file}"

            mv -nT \
                "$tmp/wofs_${file}" \
                "$target"

        fi

        [[ -s "$target" && ! -L "$target" ]] ||
            die "Auxiliary FIX installation failed: $target"

        echo "[PASS] wofs_${file}"

    done

    if [[ ! -e "$dest/AUX_SHA256SUMS" ]]; then

        mv -nT \
            "$tmp/AUX_SHA256SUMS" \
            "$dest/AUX_SHA256SUMS"

    fi

    if [[ ! -e "$dest/AUX_SOURCE.txt" &&
          ! -L "$dest/AUX_SOURCE.txt" ]]; then

        cat > "$tmp/AUX_SOURCE.txt" <<EOF
Repository: https://github.com/HongliWang-NOAA/frdd-wofs-gsi.git
Commit: $revision
Source: fix/global_ozinfo.txt
Source: fix/global_pcpinfo.txt
Status: Provisional defaults pending scientific confirmation
EOF

        mv -nT \
            "$tmp/AUX_SOURCE.txt" \
            "$dest/AUX_SOURCE.txt"

    fi

    verify_fix "$dest" "$dest/AUX_SHA256SUMS"

    echo "[PASS] GSI auxiliary FIX completed"
)


#=======================================================================
# CRTM symbolic-link validation
#=======================================================================

verify_crtm_links() {

    local root="$1"
    local link
    local target

    root="$(realpath -e "$root")"

    while IFS= read -r -d '' link; do

        target="$(realpath -e "$link")" ||
            die "Broken CRTM symbolic link: $link"

        case "$target" in

            "$root"/*)
                ;;

            *)
                die "External CRTM symbolic link: $link -> $target"
                ;;

        esac

    done < <(find "$root" -type l -print0)

    echo "[PASS] CRTM symbolic links verified"
}


#=======================================================================
# 7. CRTM baseline coefficients
#=======================================================================

install_crtm_baseline() (

    echo
    echo "===== CRTM 2.2.3 baseline coefficients ====="

    local root="$FIX_ROOT/CRTM"
    local dest="$root/crtm_coeffs_2.2.3"
    local manifest="$root/SHA256SUMS"

    local src
    local tmp

    [[ ! -L "$root" && ! -L "$dest" ]] ||
        die "CRTM installation directory must not be a symbolic link"

    mkdir -p "$root"

    # Existing installation: verify, do not overwrite.

    if [[ -e "$dest" ]]; then

        [[ -d "$dest" ]] ||
            die "Invalid CRTM directory: $dest"

        [[ -s "$manifest" && ! -L "$manifest" ]] ||
            die "Missing or invalid CRTM baseline checksum manifest"

        verify_fix "$dest" "$manifest"

        verify_crtm_links "$dest"

        echo "[PASS] Existing CRTM baseline verified"

        exit 0

    fi

    # New installation requires an explicit source directory.

    src="${CRTM_BASELINE_SOURCE:-}"

    [[ -n "$src" && -d "$src" ]] ||
        die "Set CRTM_BASELINE_SOURCE to the CRTM 2.2.3 dataset"

    src="$(realpath -e "$src")"

    [[ ! -e "$manifest" && ! -L "$manifest" ]] ||
        die "Unexpected existing CRTM checksum manifest"

    [[ ! -e "$root/SOURCE.txt" &&
       ! -L "$root/SOURCE.txt" ]] ||
        die "Unexpected existing CRTM source metadata"

    tmp="$(mktemp -d "$root/.baseline.XXXXXXXX")"

    trap 'rm -rf -- "$tmp"' EXIT

    mkdir "$tmp/dataset"

    echo "[INFO] CRTM source: $src"

    cp -a "$src/." "$tmp/dataset/"

    diff -qr --no-dereference \
        "$src" "$tmp/dataset"

    verify_crtm_links "$tmp/dataset"

    # Reject empty coefficient datasets.

    [[ "$(find "$tmp/dataset" -type f | wc -l)" -gt 0 ]] ||
        die "Empty CRTM coefficient dataset"

    # Record checksums before installing supplemental ABI files.

    (
        cd "$tmp/dataset"

        find . -type f -print0 |
            LC_ALL=C sort -z |
            xargs -0 -r sha256sum

    ) > "$tmp/SHA256SUMS"

    verify_fix "$tmp/dataset" "$tmp/SHA256SUMS"

    cat > "$tmp/SOURCE.txt" <<EOF
Component: CRTM coefficients
Version: 2.2.3
Source: $src
Installed: $(date -u)
EOF

    chmod 2755 "$tmp/dataset"

    mv -nT "$tmp/dataset" "$dest"

    [[ ! -e "$tmp/dataset" ]] ||
        die "CRTM baseline publication failed"

    mv -nT "$tmp/SHA256SUMS" "$manifest"

    mv -nT "$tmp/SOURCE.txt" "$root/SOURCE.txt"

    verify_fix "$dest" "$manifest"

    verify_crtm_links "$dest"

    echo "[PASS] CRTM baseline installation completed"
)


#=======================================================================
# 8. GOES ABI supplemental coefficients
#=======================================================================

install_crtm_abi() (

    echo
    echo "===== GOES ABI CRTM coefficients ====="

    local root="$FIX_ROOT/CRTM"
    local dest="$root/crtm_coeffs_2.2.3"

    local manifest="$root/ABI_SHA256SUMS"

    local src
    local sensor
    local coeff
    local file
    local tmp

    local files=()

    for sensor in abi_g16 abi_g17 abi_g18 abi_g19; do

        for coeff in SpcCoeff TauCoeff; do

            files+=("${sensor}.${coeff}.bin")

        done

    done

    [[ -d "$dest" && ! -L "$dest" ]] ||
        die "CRTM baseline is not installed"

    # Existing ABI installation: verify without requiring source access.

    if [[ -e "$manifest" || -L "$manifest" ]]; then

        [[ -s "$manifest" && ! -L "$manifest" ]] ||
            die "Invalid ABI checksum manifest"

        for file in "${files[@]}"; do

            [[ -s "$dest/$file" && ! -L "$dest/$file" ]] ||
                die "Missing or invalid ABI coefficient: $file"

        done

        tmp="$(mktemp -d "$root/.abi_verify.XXXXXXXX")"

        trap 'rm -rf -- "$tmp"' EXIT

        (
            cd "$dest"

            sha256sum "${files[@]}"

        ) > "$tmp/ABI_SHA256SUMS"

        cmp -s "$tmp/ABI_SHA256SUMS" "$manifest" ||
            die "ABI coefficient checksum mismatch"

        verify_fix "$dest" "$manifest"

        echo "[PASS] Existing eight ABI coefficients verified"

        exit 0

    fi

    # New or incomplete ABI installation requires source data.

    src="${CRTM_ABI_SOURCE:-}"

    [[ -n "$src" && -d "$src" ]] ||
        die "Set CRTM_ABI_SOURCE to the ABI coefficient directory"

    src="$(realpath -e "$src")"

    tmp="$(mktemp -d "$root/.abi_install.XXXXXXXX")"

    trap 'rm -rf -- "$tmp"' EXIT

    # Validate all inputs and conflicts before installing anything.

    for file in "${files[@]}"; do

        [[ -f "$src/$file" &&
           -r "$src/$file" &&
           -s "$src/$file" ]] ||
            die "Missing ABI source coefficient: $src/$file"

        if [[ -e "$dest/$file" || -L "$dest/$file" ]]; then

            [[ -f "$dest/$file" && ! -L "$dest/$file" ]] ||
                die "Invalid ABI destination: $dest/$file"

            cmp -s "$src/$file" "$dest/$file" ||
                die "Conflicting ABI coefficient: $file"

        fi

        install -m 644 \
            "$src/$file" "$tmp/$file"

        cmp -s "$src/$file" "$tmp/$file" ||
            die "ABI staging verification failed: $file"

    done

    (
        cd "$tmp"

        sha256sum "${files[@]}"

    ) > "$tmp/ABI_SHA256SUMS"

    # Install missing coefficients only.

    for file in "${files[@]}"; do

        if [[ ! -e "$dest/$file" ]]; then

            mv -nT "$tmp/$file" "$dest/$file"

        fi

        [[ -s "$dest/$file" && ! -L "$dest/$file" ]] ||
            die "Invalid installed ABI coefficient: $file"

        cmp -s "$src/$file" "$dest/$file" ||
            die "ABI coefficient verification failed: $file"

        echo "[PASS] $file"

    done

    verify_fix "$dest" "$tmp/ABI_SHA256SUMS"

    mv -nT "$tmp/ABI_SHA256SUMS" "$manifest"

    if [[ ! -e "$root/ABI_SOURCE.txt" &&
          ! -L "$root/ABI_SOURCE.txt" ]]; then

        cat > "$tmp/ABI_SOURCE.txt" <<EOF
SOURCE=$src
DESTINATION=$dest
INSTALLATION_METHOD=PHYSICAL_COPY
SENSORS=abi_g16,abi_g17,abi_g18,abi_g19
FILE_COUNT=8
EOF

        mv -nT \
            "$tmp/ABI_SOURCE.txt" \
            "$root/ABI_SOURCE.txt"

    fi

    verify_fix "$dest" "$manifest"

    echo "[PASS] Eight ABI coefficients installed"
)


# Execute additional DA FIX installations under the existing lock.

install_gsi_aux_fix

install_crtm_baseline

install_crtm_abi

# Confirm that supplemental installation did not alter baseline files.

verify_fix \
    "$FIX_ROOT/CRTM/crtm_coeffs_2.2.3" \
    "$FIX_ROOT/CRTM/SHA256SUMS"

verify_crtm_links \
    "$FIX_ROOT/CRTM/crtm_coeffs_2.2.3"


# Final summary.
echo
echo "=================================================="
echo "[PASS] WoFS FIX installation completed"
echo "=================================================="

du -sh \
    "$FIX_ROOT/UPP" \
    "$FIX_ROOT/WPS" \
    "$FIX_ROOT/WRF" \
    "$FIX_ROOT/cartopy" \
    "$FIX_ROOT/GSI" \
    "$FIX_ROOT/CRTM"

echo
echo "FIX root: $FIX_ROOT"


echo "WOFS_FIX_INSTALL_SUCCESS"
