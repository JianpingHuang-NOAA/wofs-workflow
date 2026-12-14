"""Opt-in RRFSDAS 938-record compression trial. Never edit the source."""
import argparse, csv, math, os, shutil, subprocess, tempfile
from pathlib import Path
import numpy as np
import eccodes as ec
import yaml

HOME = Path(__file__).resolve().parents[2]
CONFIG = HOME/'parm/ic_prep_rrfs/grib2_packing.yaml'
PARTS = ['GRIBFILE.AA'+c for c in 'ABCDE']
KEYS = 'discipline parameterCategory parameterNumber typeOfFirstFixedSurface scaleFactorOfFirstFixedSurface scaledValueOfFirstFixedSurface'.split()


def schema(vtable, mode=938):
    cfg=yaml.safe_load(CONFIG.read_text())
    result={}
    for line in vtable.read_text().splitlines():
        a=[v.strip() for v in line.split('|')]
        if not a[0].isdigit():
            continue
        d,c,n,k=map(int,a[7:11])
        name=a[4]
        if (name,k) in {('PMSL',101),('SNOWH',1)} or (mode==938 and (name,k) in {('UU',103),('VV',103)}):
            continue
        if k==106:
            name=name[:5]
        rule=cfg['hybrid' if k==105 else 'other'][name]
        for lev in (range(1,66) if k==105 else [int(a[2])]):
            key=(d,c,n,k,2 if k==106 else 0,lev)
            if key in result:
                raise ValueError(key)
            result[key]=(name,rule)
    if mode not in (938,940) or len(result)!=mode:
        raise ValueError('Unexpected Vtable entry count')
    return result


def scale(rule,x):
    if rule=='keep' or np.ptp(x)==0:
        return None
    if isinstance(rule,int):
        return 0,math.ceil(math.log2(float(np.ptp(x))/(2**rule-1)))
    return tuple(rule)


def convert(raw,db,tmp):
    if db is None:
        return raw
    src=tmp/'input.grb'
    dst=tmp/'output.grb'
    src.write_bytes(raw)
    dst.unlink(missing_ok=True)
    subprocess.run(['wgrib2',str(src),'-set_grib_type','c3','-set_grib_max_bits','24',
                    '-set_scaling',str(db[0]),str(db[1]),'-grib_out',str(dst)],
                   check=True,stdout=subprocess.DEVNULL,env=dict(os.environ,OMP_NUM_THREADS='1'))
    return dst.read_bytes()


def read(raw):
    h=ec.codes_new_from_message(raw)
    try:
        get=lambda k:ec.codes_get_long(h,k)
        if get('totalLength')!=len(raw) or get('numberOfMissing') or get('edition')!=2:
            raise ValueError('Unexpected message length, missing values or edition')
        x=ec.codes_get_values(h)
        if not np.isfinite(x).all():
            raise ValueError('Nonfinite data')
        key=tuple(map(get,KEYS))
        meta=tuple(map(get,'dataDate dataTime forecastTime indicatorOfUnitOfTimeRange Ni Nj'.split()))
        return key,meta,x,get('dataRepresentationTemplateNumber')
    finally:
        ec.codes_release(h)


def sections(raw):
    # Require identical GRIB2 identification, grid and product sections.
    pos=16
    while raw[pos+4]<5:
        size=int.from_bytes(raw[pos:pos+4],'big')
        if size<5: raise ValueError('Invalid section')
        pos+=size
    return raw[:8]+raw[16:pos]


def messages(stream):
    while header:=stream.read(16):
        size=int.from_bytes(header[8:],'big')
        if header[:4]!=b'GRIB' or len(header)!=16 or not 20<=size<2**31:
            raise ValueError('Invalid GRIB header')
        raw=header+stream.read(size-16)
        if len(raw)!=size or raw[-4:]!=b'7777':
            raise ValueError('Truncated GRIB')
        yield raw


def error_stats(x,y,db):
    diff=y-x
    peak=float(np.max(np.abs(diff)))
    step=0 if db is None else 10.**db[0]*2.**db[1]
    tol=0 if db is None else .5*step+4*np.finfo('f4').eps*float(np.max(np.abs(x)))
    if peak>tol or (np.min(x)>=0 and np.min(y)<0):
        raise ValueError(('error bound or sign',peak,tol))
    return [step,peak,np.sqrt(np.mean(diff**2)),np.mean(diff),
            np.count_nonzero(x>0),np.count_nonzero((x>0)&(y==0))]


def repack(src,dst,vtable,cycle):
    if not shutil.which('wgrib2'):
        raise RuntimeError('Load wgrib2 first')
    mode=int(os.getenv("RRFS_RECORDS","938"))
    remaining=schema(vtable,mode)
    dst.mkdir()
    before=after=zeroed=0
    with tempfile.TemporaryDirectory() as wd, (dst/'errors.csv').open('x') as report:
        writer=csv.writer(report)
        writer.writerow('part field type level D B input_bytes output_bytes template step max_abs rmse bias positive positive_to_zero'.split())
        for part,expected in zip(PARTS,[210+mode-938,182,182,182,182]):
            count=0
            with (src/part).open('rb') as inp,(dst/part).open('xb') as out:
                for raw in messages(inp):
                    key,meta,x,_=read(raw)
                    if meta!=(int(cycle[:8]),1400,1,1,2481,1201) or cycle[8:]!='15':
                        raise ValueError(('Unexpected time/grid',meta))
                    name,rule=remaining.pop(key)
                    db=scale(rule,x)
                    packed=convert(raw,db,Path(wd))
                    k,m,y,template=read(packed)
                    if (k,m)!=(key,meta) or sections(raw)!=sections(packed):
                        raise ValueError(('metadata changed',key))
                    if db and template!=3:
                        raise ValueError(('expected spatial differencing',key,template))
                    stats=error_stats(x,y,db)
                    writer.writerow([part,name,key[3],key[5],*(db or ('','')),len(raw),len(packed),template,*stats])
                    zeroed+=stats[-1]
                    out.write(packed)
                    count+=1
                    before+=len(raw)
                    after+=len(packed)
                if count!=expected or out.tell()>=2**31:
                    raise ValueError((part,count,out.tell()))
            report.flush()
            print(part,count,flush=True)
    if remaining: raise ValueError('Incomplete inventory')
    print(f'PACKING_CHECK_PASS records={mode} original={before} packed={after} reduction={100*(1-after/before):.2f}% below_2GiB={after<2**31} positive_to_zero={zeroed}')


def trial(member,out,cycle):
    if out.exists(): raise FileExistsError(out)
    if (member/'IC_PREP_RRFS_SUCCESS').read_text().split()[:4]!=[cycle[:8]+'14','F01',f'{cycle[:4]}-{cycle[4:6]}-{cycle[6:8]}_15',member.name]:
        raise ValueError('Member/cycle mismatch')
    subprocess.run(['sha256sum','-c','SHA256SUMS'],cwd=member,check=True)
    from integrate import assemble
    with tempfile.TemporaryDirectory(dir=out.parent) as t:
        stage=Path(t)/member.name
        stage.mkdir()
        shutil.copyfile(member/'Vtable',stage/'Vtable')
        repack(member/'parts',stage/'parts',stage/'Vtable',cycle)
        (stage/'parts/errors.csv').rename(stage/'errors.csv')
        shutil.copyfile(CONFIG,stage/CONFIG.name)
        with (stage/'SHA256SUMS').open('w') as f:
            subprocess.run(['sha256sum','Vtable',*['parts/'+p for p in PARTS]],cwd=stage,stdout=f,check=True)
        assemble(stage,int(member.name[1:]))
        stage.rename(out)


if __name__=='__main__':
    p=argparse.ArgumentParser()
    p.add_argument('member',type=Path)
    p.add_argument('out',type=Path)
    p.add_argument('cycle')
    args=p.parse_args()
    trial(args.member,args.out,args.cycle)
