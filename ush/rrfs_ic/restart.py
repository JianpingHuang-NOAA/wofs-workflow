"""FV3 CONUS restart reader. No FV3 history-file dependency."""
from contextlib import ExitStack
from datetime import datetime,timedelta
import numpy as np
from netCDF4 import Dataset
import yaml

class Restart(ExitStack):
    def __init__(self,case,member):
        super().__init__()
        self.case=case
        self.key='m%03d'%member
    def __enter__(self):
        try:
            self.load()
            return self
        except BaseException:
            self.close()
            raise
    def load(self):
        path=self.case/self.key
        c=yaml.safe_load((path/'case.yaml').read_text())
        self.start=datetime.strptime(c['cycle'],'%Y%m%d%H')
        self.lead=c['lead']
        valid=self.start+timedelta(hours=self.lead)
        prefix=valid.strftime('%Y%m%d.%H%M%S.')
        clock=(path/(prefix+'coupler.res')).read_text().splitlines()
        if [list(map(int,s.split()[:6])) for s in clock if 'model time' in s.lower() or 'model start time' in s.lower()] != [list(t.timetuple()[:6]) for t in (self.start,valid)]:
            raise ValueError('bad restart time')
        i,I,j,J=c['bounds']
        self.shape=(J-j+1,I-i+1)
        self.vars={}
        def add(p,names,shape):
            f=self.enter_context(Dataset(str(p)))
            for n in names.split():
                v=f[n]
                if v.shape!=shape: raise ValueError((n,v.shape,shape))
                self.vars[n]=v
        for folder in [self.case/'fix',self.case/'extra'/self.key]:
            if (folder/'case.yaml').exists() and yaml.safe_load((folder/'case.yaml').read_text())!=c:
                raise ValueError('case mismatch '+str(folder))
        add(self.case/'fix/coordinates.nc','geolat geolon',self.shape)
        d=(1,)+self.shape
        a=(1,65)+self.shape
        core=path/(prefix+'fv_core.res.tile1.nc')
        add(core,'ua va T delp DZ',a)
        add(core,'phis',d)
        add(path/(prefix+'fv_tracer.res.tile1.nc'),'sphum liq_wat ice_wat rainwat snowwat graupel',a)
        self.extra=self.case/'extra'/self.key/'numbers.nc'
        if self.extra.exists(): add(self.extra,'rain_nc water_nc ice_nc',a)
        s=path/(prefix+'sfc_data.nc')
        add(s,'slmsk t2m q2m tsfc fice canopy snwdph sheleg',d)
        add(s,'tslb smois sh2o',(1,9)+self.shape)
        add(path/(prefix+'fv_srf_wnd.res.tile1.nc'),'u_srf v_srf',d)
        with Dataset(str(path/(prefix+'fv_core.res.nc'))) as f:
            ak,bk=[np.asarray(f[k][:]).ravel() for k in ('ak','bk')]
            if len(ak)!=66 or len(bk)!=66 or bk[0]!=0 or bk[-1]!=1 or not 0<ak[0]<5000:
                raise ValueError('check ak,bk and vertical order')
            self.top=float(ak[0])
    def read(self,n,k=None):
        v=self.vars[n]
        x=v[:] if v.ndim==2 else (v[0] if k is None else v[0,k])
        if np.ma.is_masked(x) or not np.isfinite(x).all() or np.max(np.abs(x))>1e15:
            raise ValueError(('invalid values',n,k))
        return np.asarray(x,dtype='f8')
    def levels(self):
        # Same pressure midpoint and log-pressure height as UPP INITPOST_NETCDF.f
        p=np.full(self.shape,self.top)
        for k in range(65):
            dp=self.read('delp',k)
            if np.any(dp<=0): raise ValueError(('delp',k))
            p+=dp
        if p.min()<15000 or p.max()>120000: raise ValueError('surface pressure outside test bounds')
        z=self.read('phis')/9.80665
        yield 0,p,z
        for k in reversed(range(65)):
            upper=p-self.read('delp',k)
            dz=abs(self.read('DZ',k))
            mid=(p+upper)/2
            if np.any(dz==0): raise ValueError(('zero DZ',k))
            yield k+1,mid,z+dz*np.log(mid/p)/np.log(upper/p)
            p,z=upper,z+dz
