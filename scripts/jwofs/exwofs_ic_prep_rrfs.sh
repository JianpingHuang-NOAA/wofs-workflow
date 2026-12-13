#!/bin/bash
set -euo pipefail
cd "${DATA:?}"
code=$USHWOfS/rrfs_ic
for dir in fix "$MEM" "extra/$MEM"; do
    (cd "$COMINrrfs/$dir" && sha256sum -c SHA256SUMS)
done
table=Vtable.WoFS.ICs
if [[ ${RRFS_RECORDS:-938} == 942 ]]; then
    table=Vtable.WoFS.RRFSDAS
fi
cp "$PARMWOfS/wps/tables/$table" Vtable
"$WOFS_PYTHON" -u "$code/encode.py" "$COMINrrfs" --member "$MEMBER" \
    --vtable "$DATA/Vtable" --trial --split --output "$DATA/parts"
if [[ -n ${RRFS_REFERENCE:-} ]]; then
    [[ $CDATE == 2026121215 && $MEM == m001 ]] || exit 2
    for name in GRIBFILE.AA{A..E}; do
        cmp "$RRFS_REFERENCE/$name" "parts/$name"
    done
    echo "REFERENCE_BITWISE_PASS $RRFS_REFERENCE"
fi
"$WOFS_PYTHON" "$code/publish.py"
