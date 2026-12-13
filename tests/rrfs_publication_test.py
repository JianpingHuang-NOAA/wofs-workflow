"""Exercise the actual shell chain with tiny NetCDF inputs through GRIB2 publication."""
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import yaml
import numpy as np
from netCDF4 import Dataset

repo = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory() as td:
    root=Path(td)
    for path in ['workflow/shell/ic_prep_rrfs','J-jobs','scripts/jwofs','ush/rrfs_ic','parm/wps']:
        shutil.copytree(repo/path,root/path)
    # Scale down only the test copy's grid to avoid any large output.
    for name in ['preflight','inventory','encode']:
        p=root/'ush/rrfs_ic'/(name+'.py')
        p.write_text(p.read_text().replace('[1428, 3635, 123, 1600]','[0, 3, 0, 2]')
                     .replace('(2481,1201)','(4,3)').replace('[-127,22,-65,52]','[-99,35,-98.925,35.05]'))
    case=root/'enkfrrfs.20261213/14'
    m=case/'m002'
    src=case/'extra/m002'
    fix=case/'fix'
    for folder in [fix,m,src]:
        folder.mkdir(parents=True)
        (folder/'case.yaml').write_text(yaml.safe_dump(dict(cycle='2026121314',lead=1,bounds=[0,3,0,2])))
    stamp='20261213.150000.'
    (m/(stamp+'coupler.res')).write_text('2026 12 13 14 0 0 Model start time\n2026 12 13 15 0 0 Current model time\n')
    with Dataset(str(m/(stamp+'fv_core.res.nc')),'w') as f:
        f.createDimension('z',66)
        f.createVariable('ak','f4','z')[:]=np.linspace(200,0,66)
        f.createVariable('bk','f4','z')[:]=np.linspace(0,1,66)
    def make(path,items):
        with Dataset(str(path),'w') as f:
            for n,l in [('t',1),('z',65),('s',9),('y',3),('x',4)]: f.createDimension(n,l)
            for dims,names in items.items():
                for name in names.split():
                    v=f.createVariable(name,'f4',tuple(dims))
                    v[:]=dict(geolat=35+np.indices((3,4))[0]*.025,geolon=-99+np.indices((3,4))[1]*.025,delp=1500,DZ=-100,phis=0,T=260,t2m=295,q2m=.005,ua=np.arange(12).reshape(3,4)).get(name,1)
    make(fix/'coordinates.nc',{'yx':'geolat geolon'})
    make(m/(stamp+'fv_core.res.tile1.nc'),{'tzyx':'ua va T delp DZ','tyx':'phis'})
    make(m/(stamp+'fv_tracer.res.tile1.nc'),{'tzyx':'sphum liq_wat ice_wat rainwat snowwat graupel'})
    make(src/'numbers.nc',{'tzyx':'rain_nc water_nc ice_nc'})
    make(m/(stamp+'fv_srf_wnd.res.tile1.nc'),{'tyx':'u_srf v_srf'})
    make(m/(stamp+'sfc_data.nc'),{'tyx':'slmsk t2m q2m tsfc fice canopy snwdph sheleg','tsyx':'tslb smois sh2o'})
    for folder in [fix,m,src]:
        rows=[hashlib.sha256(p.read_bytes()).hexdigest()+'  '+p.name for p in folder.iterdir()]
        (folder/'SHA256SUMS').write_text('\n'.join(rows)+'\n')
    env=dict(os.environ,RRFS_ROOT=td,RRFS_ENV='inherited',RRFS_SCRATCH=td,
             RRFS_COMOUT=str(root/'out'),PYTHON_BIN=sys.executable)
    for key in ('SLURM_JOB_ID','RRFS_REFERENCE','RRFS_WIND_ROOT','RRFS_WIND_SOURCE','RRFS_SNOW_UNIT','RRFS_RECORDS'):
        env.pop(key,None)
    launcher=root/'workflow/shell/ic_prep_rrfs/jwofs_ic_prep_rrfs.sh'
    def run(member,action,ok):
        result=subprocess.run(['bash',launcher,'2026121315',member,action],env=env,
                              stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True)
        if (result.returncode==0)!=ok:
            raise RuntimeError(result.stdout)
    run('31','check',False)
    run('2','check',True)
    run('002','run',True)
    out=root/'out/m002'
    assert (out/'IC_PREP_RRFS_SUCCESS').exists()
    assert not list(out.glob('FILE:*'))
    assert len(list((out/'parts').glob('GRIBFILE.*')))==5
    subprocess.run(['sha256sum','--quiet','-c','SHA256SUMS'],cwd=out,check=True)
    joined=out/'wrfnat_rrfsdas_newse_mem0002_01.grib2'
    expected=b''.join(p.read_bytes() for p in sorted((out/'parts').glob('GRIBFILE.*')))
    assert joined.read_bytes()==expected
    view=out.parent/'ModifyRRFSDASWorkflowTask/mem02'/joined.name
    assert view.samefile(joined)
    view.unlink()
    joined.unlink()
    Path(str(joined)+'.sha256').unlink()
    cmd=[sys.executable,root/'ush/rrfs_ic/integrate.py',out,'2','2026121315']
    subprocess.run(cmd,check=True)
    assert view.samefile(joined)
    assert joined.read_bytes()==expected
    subprocess.run(['sha256sum','--quiet','-c',joined.name+'.sha256'],cwd=out,check=True)
    subprocess.run(cmd,check=True)
    assert subprocess.run(cmd[:-1]+['2026121215'],capture_output=True).returncode
    run('2','run',False)
    shutil.rmtree(out)
    view.unlink()
    env.update(RRFS_RECORDS='942',RRFS_SNOW_UNIT='mm')
    run('2','check',False)
    env.update(RRFS_WIND_SOURCE='verified_10m_earth_ms')
    run('2','run',True)
    import eccodes as ec
    n=0
    got={}
    with joined.open('rb') as stream:
        while (h:=ec.codes_grib_new_from_file(stream)) is not None:
            n+=1
            key=tuple(ec.codes_get_long(h,k) for k in ('discipline','parameterCategory','parameterNumber','typeOfFirstFixedSurface','scaledValueOfFirstFixedSurface'))
            if key[3]!=105:
                got[key]=ec.codes_get_values(h)
            ec.codes_release(h)
    assert n==942
    for key,value in [((0,3,1,101,0),97700),((0,1,11,1,0),.001),((0,2,2,103,10),1),((0,2,3,103,10),1)]:
        np.testing.assert_allclose(got[key],value,rtol=1e-5)
    assert view.samefile(joined)
    shutil.rmtree(out)
    view.unlink()
    (src/'numbers.nc').write_bytes(b'corrupt')
    run('2','run',False)
    assert not out.exists()
    print('RRFS_PUBLICATION_938_942_PASS')
