"""Run locally. When wgrib2 is present also exercise the native c3 writer."""
import sys,shutil,tempfile
from pathlib import Path
import numpy as np
import eccodes as ec
home=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(home/'ush/rrfs_ic'))
import packing as p
rules=p.schema(home/'parm/wps/tables/Vtable.WoFS.ICs')
assert len(p.schema(home/'parm/wps/tables/Vtable.WoFS.ICs',940))==940
assert len(rules)==938 and sum(key[3]==105 for key in rules)==910
assert p.scale(14,np.ones(10)) is None
assert p.scale('keep',np.arange(5)) is None
assert p.scale(14,np.arange(8193))==(0,0)
try:
    p.error_stats(np.ones(4),np.zeros(4),(0,-4))
except ValueError:
    pass
else:
    raise AssertionError('error bound ignored')
h=ec.codes_grib_new_from_samples('regular_ll_sfc_grib2')
ec.codes_set(h,'bitsPerValue',24)
ec.codes_set_values(h,211+30*np.random.default_rng(13).random(ec.codes_get_long(h,'numberOfPoints')))
raw=ec.codes_get_message(h)
ec.codes_release(h)
key,meta,x,_=p.read(raw)
assert p.error_stats(x,x,None)[1]==0
print('PACKING_SCHEMA_AND_BOUNDS_PASS')
with tempfile.TemporaryDirectory() as t:
    for db in [(0,-4),(-2,0),p.scale(14,x)]:
        if shutil.which('wgrib2'):
            compressed=p.convert(raw,db,Path(t))
        else:
            # Exercise readback against ecCodes-generated GRIB2 with spatial differencing.
            h=ec.codes_new_from_message(raw)
            ec.codes_set(h,'packingType','grid_complex_spatial_differencing')
            ec.codes_set(h,'orderOfSpatialDifferencing',2)
            ec.codes_set(h,'bitsPerValue',14)
            ec.codes_set_values(h,x)
            compressed=ec.codes_get_message(h)
            ec.codes_release(h)
        k,m,y,template=p.read(compressed)
        assert template==3 and k==key and m==meta
        assert p.sections(raw)==p.sections(compressed)
        p.error_stats(x,y,db)
print('WGRIB2_SMOKE_PASS' if shutil.which('wgrib2') else 'ECCODES_READBACK_PASS (native wgrib2 test skipped)')
