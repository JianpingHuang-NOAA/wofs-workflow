#!/usr/bin/env python3
"""Select and stage one explicit cycle's observations without changing GSI row settings."""
import argparse
import filecmp
import os
import shutil
import tempfile
from datetime import datetime
from pathlib import Path

PRODUCTS = {'dbz': ('dbzobs', 'dbzobs.nc'), 'vr': ('vrobs', 'vrobs.nc'),
            'cwp': ('cwpobs', 'cwpobs.nc'), 'abi': ('goes', 'goes.nc'),
            'okmeso': ('okmeso', 'okmeso.mdf'),
            'prepbufr': ('prepbufr', 'prepbufr')}


def selection(path, cycle):
    rows = {}
    for line in path.read_text().splitlines():
        line = line.partition('#')[0].strip()
        if not line:
            continue
        time, *types = line.split()
        if len(time) != 12 or datetime.strptime(time, '%Y%m%d%H%M').strftime('%Y%m%d%H%M') != time:
            raise ValueError(f'Invalid cycle: {time}')
        if time in rows or not types or len(set(types)) != len(types) or set(types) - PRODUCTS.keys():
            raise ValueError(f'Invalid or duplicate selection: {line}')
        if 'dbz' not in types:
            raise ValueError('DBZ is required by the current reflectivity/noise workflow')
        if 'prepbufr' in types and time[-2:] != '15':
            raise ValueError(f'PREPBUFR requires HH:15: {time}')
        rows[time] = set(types)
    if cycle not in rows:
        raise ValueError(f'No observation selection for {cycle}')
    return rows[cycle]


def filtered_namelist(path, selected):
    lines = path.read_text().splitlines(keepends=True)
    start = [i for i, line in enumerate(lines) if line.strip() == 'OBS_INPUT::']
    if len(start) != 1:
        raise ValueError('Expected one OBS_INPUT:: table')
    a = start[0]
    b = next(i for i in range(a+1, len(lines)) if lines[i].strip() == '::')
    allowed = {v[1] for v in PRODUCTS.values()}
    found = set()
    seen_rows = set()
    table = []
    for line in lines[a+1:b]:
        s = line.strip()
        if not s or s.startswith('!'):
            table.append(line)
            continue
        key = tuple(s.split()[:4])
        name = key[0]
        if len(key) != 4 or name not in allowed or key in seen_rows:
            raise ValueError(f'Unexpected or duplicate observation table row: {line}')
        seen_rows.add(key)
        found.add(name)
        if name in selected:
            table.append(line)
    if not selected <= found:
        raise ValueError(f'Missing selected observation rows: {selected-found}')
    return ''.join(lines[:a+1] + table + lines[b:])



def validate_existing_snapshot(output, files, namelist):
    """Validate and reuse an immutable observation snapshot."""

    if output.is_symlink() or not output.is_dir():
        raise ValueError(f'Invalid observation snapshot: {output}')

    metadata = {
        'gsiparm.anl': namelist,
        'selected.txt': ''.join(
            f'{name}\n' for name in files
        ),
        'sources.tsv': ''.join(
            f'{name}\t{src.resolve()}\n'
            for name, src in files.items()
        ),
    }

    expected = set(files) | set(metadata)
    actual = {p.name for p in output.iterdir()}

    if actual != expected:
        raise ValueError(
            f'Observation snapshot file inventory mismatch: '
            f'missing={sorted(expected-actual)}, '
            f'unexpected={sorted(actual-expected)}'
        )

    for name in expected:
        target = output / name

        if (
            target.is_symlink()
            or not target.is_file()
            or target.stat().st_size == 0
        ):
            raise ValueError(
                f'Invalid snapshot file: {target}'
            )

    for name, src in files.items():
        if not filecmp.cmp(
            src, output / name, shallow=False
        ):
            raise ValueError(
                f'Observation snapshot content mismatch: {name}'
            )

        print(f'[PASS] Observation bytes verified: {name}')

    for name, expected_text in metadata.items():
        if (output / name).read_bytes() != expected_text.encode():
            raise ValueError(
                f'Observation snapshot metadata mismatch: {name}'
            )

        print(f'[PASS] Observation metadata verified: {name}')

    print(f'[PASS] Existing observation snapshot reused: {output}')


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('selection', type=Path)
    p.add_argument('cycle')
    p.add_argument('radar', type=Path)
    p.add_argument('satellite', type=Path)
    p.add_argument('template', type=Path)
    p.add_argument('output', type=Path, nargs='?')
    a = p.parse_args()
    types = selection(a.selection, a.cycle)
    files = {}
    for kind, (product, name) in PRODUCTS.items():
        if kind not in types:
            continue
        if kind in ('okmeso', 'prepbufr'):
            conventional = os.environ.get('DA_CONVENTIONAL_INPUT_DIR')
            if not conventional:
                raise ValueError('DA_CONVENTIONAL_INPUT_DIR is required')
            src = Path(conventional) / a.cycle / name
        else:
            if kind in ('dbz', 'vr'):
                root = a.radar / a.cycle
            else:
                root = a.satellite / a.cycle
                if not root.is_dir():
                    root = a.satellite
            src = root / f'{a.cycle[-4:]}-{product}.nc'
        if not src.is_file() or not src.stat().st_size or not os.access(src, os.R_OK):
            raise ValueError(f'Missing selected observation: {src}')
        files[name] = src
    if 'abi' in types and os.environ.get('GSI_ABI_INPUT_CONFIRMED') != 'YES':
        raise ValueError('ABI requires GSI_ABI_INPUT_CONFIRMED=YES')
    namelist = filtered_namelist(a.template, set(files))

    if 'okmeso' in types:
        geoinfo = os.environ.get('DA_OKMESO_GEOINFO')
        if not geoinfo:
            raise ValueError('DA_OKMESO_GEOINFO is required')

        src = Path(geoinfo)
        if not src.is_file() or not src.stat().st_size or not os.access(src, os.R_OK):
            raise ValueError(f'Invalid Mesonet metadata: {src}')

        files['geoinfo.csv'] = src
    if a.output is not None:
        if a.output.exists() or a.output.is_symlink():
            validate_existing_snapshot(a.output, files, namelist)
            return
        stage = Path(tempfile.mkdtemp(prefix='.obs_input.', dir=a.output.parent))
        try:
            for name, src in files.items():
                shutil.copyfile(src, stage / name)
            (stage / 'gsiparm.anl').write_text(namelist)
            (stage / 'selected.txt').write_text(''.join(f'{name}\n' for name in files))
            (stage / 'sources.tsv').write_text(''.join(f'{name}\t{src.resolve()}\n' for name, src in files.items()))
            for f in stage.iterdir():
                f.chmod(0o444)
            stage.chmod(0o2755)
            # Caller holds the cycle lock. Never replace an existing snapshot.
            if a.output.exists() or a.output.is_symlink():
                raise ValueError(f'Observation snapshot already exists: {a.output}')
            stage.rename(a.output)
        finally:
            if stage.exists():
                shutil.rmtree(stage)
    print(f'[PASS] {a.cycle} selected observations: {" ".join(files)}')


if __name__ == '__main__':
    main()
