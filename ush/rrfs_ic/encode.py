from datetime import timedelta
from contextlib import ExitStack
"""Experimental WPS inventory writer. For isolated validation, never publishes to COM."""
import argparse,sys,os,tempfile
from pathlib import Path
import numpy as np
from restart import Restart
from surface942 import profile, fields, f10m_winds

def table(path):
    out={}
    for line in path.read_text().splitlines():
        s=[x.strip() for x in line.split('|')]
        if not s[0].isdigit(): continue
        d,c,n,t=map(int,s[7:11])
        out[s[4],t]=(d,c,n,int(s[2]) if t in (103,106) else 0)
    return out

def xyz(lat,lon):
    a,b=np.deg2rad(lat.ravel()),np.deg2rad(lon.ravel())
    return np.column_stack([np.cos(a)*np.cos(b),np.cos(a)*np.sin(b),np.sin(a)])

def write(r,args,streams):
    mode=profile()
    if mode==942 and table(args.vtable).get(('PMSL',101))!=(0,3,1,0):
        raise ValueError('942 requires PRMSL 0/3/1 at sea level')
    counts=[0]*len(streams)
    import eccodes as ec
    from scipy.spatial import cKDTree
    t=table(args.vtable)
    h=ec.codes_grib_new_from_samples('regular_ll_sfc_grib2')
    west,south,east,north=args.box
    if not (-180<=west<east<=180 and -90<=south<north<=90 and args.step>0): raise ValueError('bounds')
    nx,ny=[round(v/args.step)+1 for v in (east-west,north-south)]
    if min(nx,ny)<2 or nx*ny>10000000: raise ValueError('target grid size')
    lon,lat=np.meshgrid(np.linspace(west,east,nx),np.linspace(north,south,ny))
    tree=cKDTree(xyz(r.read('geolat'),r.read('geolon')))
    dist,idx=tree.query(xyz(lat,lon))
    if dist.max()*6371>3.5: raise ValueError('target outside subset or too far from source center')
    del tree
    def setkeys(**kw):
        for key,v in kw.items(): ec.codes_set(h,key,v)
    setkeys(centre=7,tablesVersion=33,localTablesVersion=1,Ni=nx,Nj=ny,
            latitudeOfFirstGridPointInDegrees=north,longitudeOfFirstGridPointInDegrees=west%360,
            latitudeOfLastGridPointInDegrees=south,longitudeOfLastGridPointInDegrees=east%360,
            iDirectionIncrementInDegrees=(east-west)/(nx-1),jDirectionIncrementInDegrees=(north-south)/(ny-1),
            jScansPositively=0,uvRelativeToGrid=0,dataDate=int(r.start.strftime('%Y%m%d')),
            dataTime=r.start.hour*100,indicatorOfUnitOfTimeRange=1,forecastTime=r.lead,
            packingType='grid_simple',bitsPerValue=24)
    inventory=[]
    def emit(name,kind,x,level=0):
        d,c,n,z=t[name,kind]
        setkeys(discipline=d,parameterCategory=c,parameterNumber=n,typeOfFirstFixedSurface=kind,
                scaleFactorOfFirstFixedSurface=2 if kind==106 else 0,
                scaledValueOfFirstFixedSurface=z or level,typeOfSecondFixedSurface=255,bitsPerValue=24)
        y=x.ravel()[idx]
        if not np.isfinite(y).all(): raise ValueError(name)
        ec.codes_set_values(h,y)
        part=(65-level)//13 if kind==105 and args.split else 0
        ec.codes_write(h,streams[part])
        counts[part]+=1
        inventory.append((d,c,n,kind,2 if kind==106 else 0,z or level))
    rd=r.read
    for lev,p,z in r.levels():
        if lev==0:
            emit('PSFC',1,p)
            emit('SOILHGT',1,z)
            temp=rd('t2m')
            q=rd('q2m')
            e=q*p/(.622+.378*q)
            es=611.2*np.exp(17.67*(temp-273.15)/(temp-29.65))
            emit('RH',103,np.clip(100*e/es,0,100))
            emit('TT',103,temp)
            emit('SPECHUMD',103,q)
            emit('LANDSEA',1,(rd('slmsk')==1).astype(float))
            for a,b in [('SKINTEMP','tsfc'),('CANWAT','canopy'),('SNOW','sheleg'),('SEAICE','fice')]:
                emit(a,1,rd(b))
            if mode == 940:
                u,v=f10m_winds(r)
                emit('UU',103,u)
                emit('VV',103,v)
                del u,v
            if mode == 942:
                slp,snow,u,v=fields(r,p,z)
                emit('PMSL',101,slp)
                emit('SNOWH',1,snow)
                emit('UU',103,u)
                emit('VV',103,v)
                del slp,snow,u,v
            for k,cm in enumerate([0,1,4,10,30,60,100,160,300]):
                emit('SOILT%03d'%cm,106,rd('tslb',k))
                emit('SOILM%03d'%cm,106,rd('smois',k))
            continue
        emit('HGT',105,z,lev)
        emit('PRESSURE',105,p,lev)
        for a,b in [('TT','T'),('UU','ua'),('VV','va'),('SPECHUMD','sphum'),('QC','liq_wat'),('QR','rainwat'),('QI','ice_wat'),('QS','snowwat'),('QG','graupel'),('QNC','water_nc'),('QNI','ice_nc'),('QNR','rain_nc')]:
            if b in r.vars: emit(a,105,rd(b,lev-1),lev)
    if len(inventory)!=mode: raise ValueError('unexpected record count')
    if mode==942:
        expected=[]
        for (name,kind),(d,c,n,height) in t.items():
            for level in (range(1,66) if kind==105 else [height]):
                expected.append((d,c,n,kind,2 if kind==106 else 0,level))
        if sorted(inventory)!=sorted(expected) or len(set(expected))!=942:
            raise ValueError("Vtable coverage mismatch")
    ec.codes_release(h)
    valid=r.start+timedelta(hours=r.lead)
    expected_time=(int(valid.strftime("%Y%m%d")),valid.hour*100)
    cursor=0
    for f,count in zip(streams,counts):
        f.flush()
        print('GRIB2 part',Path(f.name).name,count,f.tell())
        if args.split and f.tell()>=2**31: raise ValueError('part at least 2 GiB')
        f.seek(0)
        for row in inventory[cursor:cursor+count]:
            h=ec.codes_grib_new_from_file(f)
            got=tuple(ec.codes_get_long(h,k) for k in ['discipline','parameterCategory','parameterNumber','typeOfFirstFixedSurface','scaleFactorOfFirstFixedSurface','scaledValueOfFirstFixedSurface'])
            if row!=got or ec.codes_get_long(h,'numberOfPoints')!=nx*ny: raise ValueError((row,got))
            if (ec.codes_get_long(h,'validityDate'),ec.codes_get_long(h,'validityTime'))!=expected_time:
                raise ValueError('unexpected GRIB valid time')
            ec.codes_release(h)
        cursor+=count
        if ec.codes_grib_new_from_file(f) is not None: raise ValueError('extra GRIB records')
    print('GRIB2 inventory readback',len(inventory),'records. Omitted Vtable entries:',
          sorted(set(t)-{(key,k) for (key,k),v in t.items() if any(x[:4]==(*v[:3],k) for x in inventory)}))

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('case',type=Path)
    p.add_argument('--member',type=int,default=1)
    p.add_argument('--vtable',type=Path,default=Path(__file__).resolve().parents[2]/'parm/wps/tables/Vtable.WoFS.ICs')
    p.add_argument('--split',action='store_true',help='Write five GRIBFILE parts into a new output directory')
    p.add_argument('--output',type=Path)
    p.add_argument('--box',nargs=4,type=float,default=[-127,22,-65,52])
    p.add_argument('--step',type=float,default=.025)
    p.add_argument('--trial',action='store_true')
    args=p.parse_args()
    with Restart(args.case,args.member) as r:
        print('Grid',r.shape,'start',r.start,'lead',r.lead,'extra numbers',r.extra.exists())
        for name in ['ua','va','u_srf','v_srf','snwdph','sheleg','tslb','smois','sphum','rain_nc']:
            if name in r.vars:
                v=r.vars[name]
                print(name,v.shape,getattr(v,'units','unknown'),getattr(v,'long_name',''))
        if not args.output:
            for lev,pres,z in r.levels():
                if lev in (0,1,32,65): print('level',lev,'Pa',pres.min(),pres.max(),'m',z.min(),z.max())
            return
        if not r.extra.exists(): raise ValueError('missing numbers.nc')
        if not args.trial: p.error('experimental output requires --trial')
        if args.output.exists(): raise FileExistsError(args.output)
        with tempfile.TemporaryDirectory(dir=str(args.output.parent)) as d:
            tmp=Path(d)/'test.grib2'
            paths=[tmp]
            if args.split:
                tmp.mkdir()
                paths=[tmp/('GRIBFILE.AA'+c) for c in 'ABCDE']
            with ExitStack() as stack:
                write(r,args,[stack.enter_context(path.open('w+b')) for path in paths])
            mode=os.getenv("RRFS_PACKING","simple")
            if mode=="c3_trial":
                if not args.split or profile() not in (938,940) or os.getenv("RRFS_REFERENCE"):
                    raise ValueError("c3_trial requires split 938/940 and no bitwise reference")
                from packing import repack
                trial=Path(d)/'c3'
                cycle=(r.start+timedelta(hours=r.lead)).strftime('%Y%m%d%H')
                repack(tmp,trial,args.vtable,cycle)
                report=args.output.parent/'packing_errors.csv'
                if report.exists(): raise FileExistsError(report)
                (trial/'errors.csv').rename(report)
                tmp=trial
            elif mode!="simple":
                raise ValueError(mode)
            if args.split:
                tmp.rename(args.output)
            else:
                os.link(tmp,args.output)
if __name__=='__main__': main()
