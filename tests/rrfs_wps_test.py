"""Synthetic integration of IC loaders. No WRF or WPS binary required."""
from pathlib import Path
import tempfile
import subprocess
import os
import sys
import shutil
import yaml
import numpy as np
from netCDF4 import Dataset

home = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory() as td:
    tmp = Path(td)
    d = tmp / 'CSP'
    geo = d / 'WPS/GEOGRID'
    geo.mkdir(parents=True)
    (geo/'GEOGRID_SUCCESS').touch()
    (geo/'geo_em.d01.nc').write_text('test')
    (geo/'namelist.wps').write_text('&share\n start_date = 1,\n end_date = 1,\n interval_seconds = 3600,\n/\n&metgrid\n/\n')
    valid = '2026-12-12_15:00:00'
    info = dict(CDATE='2026121215', region='CSP', domains=1, ts=15,
                grdpts_ew=301, grdpts_ns=301, sdate_ic=valid, edate_ic=valid)
    (d/'realtime.cfg.20261212.CSP').write_text(''.join(f"export {k}='{v}'\n" for k,v in info.items()))
    cfg = yaml.safe_load((home/'parm/wps/config.yaml').read_text())
    table = home/'parm/wps/tables'
    for k in ('ungrib','metgrid'):
        cfg[k]['table_dir'] = str(table)
    static = tmp/'static'
    static.mkdir()
    for name in 'ETAMPNEW_DATA GENPARM.TBL LANDUSE.TBL RRTMG_LW_DATA RRTMG_SW_DATA RRTM_DATA SOILPARM.TBL VEGPARM.TBL gribmap.txt tr49t67 tr49t85 tr67t85'.split():
        (static/name).touch()
    cfg['real']['static_dir'] = str(static)
    config = tmp/'config.yaml'
    config.write_text(yaml.safe_dump(cfg))
    folder = tmp/'IC_PREP_RRFS/m001'
    (folder/'parts').mkdir(parents=True)
    shutil.copyfile(table/'Vtable.WoFS.ICs', folder/'Vtable')
    for c in 'ABCDE':
        (folder/'parts'/('GRIBFILE.AA'+c)).write_bytes(b'fixture')
    (folder/'IC_PREP_RRFS_SUCCESS').write_text('2026121214 F01 2026-12-12_15 m001')
    with (folder/'SHA256SUMS').open('w') as f:
        subprocess.run(['sha256sum','Vtable',*sorted(Path('parts') / ('GRIBFILE.AA'+c) for c in 'ABCDE')],cwd=folder,stdout=f,check=True)
    def run(stage, member=1, source='RRFSDAS', ok=True, single=''):
        cwd=Path(tempfile.mkdtemp(dir=tmp))
        result=subprocess.run([sys.executable,home/f'ush/load_wps_{stage}_config.py',
            '--homewofs',home,'--comout',tmp,'--cdate','2026121215',
            '--regions' if stage=='ungrib' else '--region','CSP','--stage','IC',
            '--member',str(member),'--wps-config',config], cwd=cwd,
            env=dict(os.environ,RRFS_SINGLE_GRIB=str(single),WPS_IC_SOURCE=source,RRFS_IC_DIR=str(folder.parent)),
            capture_output=True,text=True)
        if (result.returncode==0)!=ok:
            raise AssertionError(result.stderr)
        return cwd
    u=run('ungrib')
    assert len(list(u.glob('GRIBFILE.*')))==5
    run('ungrib',31,ok=False)
    grib = folder/'wrfnat_rrfsdas_newse_mem0001_01.grib2'
    grib.write_bytes(b'fixture')
    with (folder/(grib.name+'.sha256')).open('w') as f:
        subprocess.run(['sha256sum',grib.name],cwd=folder,stdout=f,check=True)
    one = run('ungrib',single=grib)
    assert list(one.glob('GRIBFILE.*')) == [one/'GRIBFILE.AAA']
    assert (one/'GRIBFILE.AAA').resolve() == grib
    run('ungrib',2,single=grib,ok=False)
    grib.write_bytes(b'corrupt')
    run('ungrib',single=grib,ok=False)
    print('RRFS_SINGLE_LOADER_PASS')
    legacy=tmp/'INPUT/mem01'
    legacy.mkdir(parents=True)
    (legacy/'wrfnat_hrrre_newse_mem0001_01.grib2').write_bytes(b'test')
    assert len(list(run('ungrib',source='HRRRDAS').glob('GRIBFILE.*')))==1
    dst=tmp/'WPS/UNGRIB/IC/mem01'
    dst.mkdir(parents=True)
    shutil.copy(u/'expected_files.txt',dst)
    (dst/'UNGRIB_SUCCESS').touch()
    (dst/'RRFS:2026-12-12_15').write_text('fixture')
    mg=run('metgrid')
    target=d/'WPS/IC/mem01'
    target.mkdir(parents=True)
    (target/'METGRID_SUCCESS').touch()
    met=target/(mg/'expected_files.txt').read_text().strip()
    with Dataset(met,'w') as f:
        for k,n in dict(Time=1,num_metgrid_levels=66,num_soilt_levels=9,num_soilm_levels=9,y=2,x=2).items():
            f.createDimension(k,n)
        f.NUM_METGRID_SOIL_LEVELS=9
        for k in 'PRES GHT TT UU VV SPECHUMD QC QR QI QS QG QNC QNI QNR'.split():
            v=f.createVariable(k,'f4',('Time','num_metgrid_levels','y','x'))
            v[:]=np.linspace(100000,1000,66)[:,None,None] if k=='PRES' else np.arange(66)[:,None,None]
        for k in ('SOILT','SOILM'):
            f.createVariable(k,'f4',('Time','num_'+k.lower()+'_levels','y','x'))[:]=1
    text=(run('real')/'namelist.input').read_text()
    import re
    assert re.search(r'num_metgrid_levels\s*=\s*66',text)
    assert re.search(r'e_vert\s*=\s*51',text)
    with Dataset(met,'a') as f:
        f['PRES'][0,12,0,0]=100000
    run('real',ok=False)
    print('RRFS_WPS_LOADER_PASS')
