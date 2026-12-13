"""Read WPS version 5 sequential intermediate record headers."""
import struct,sys,collections
expected=(sys.argv[2] if len(sys.argv)>2 else sys.argv[1].split("FILE:")[-1]).encode()
counts=collections.Counter()
levels=collections.defaultdict(list)
with open(sys.argv[1],'rb') as f:
    def record(skip=False):
        b=f.read(4)
        if not b: return None
        n=struct.unpack('>I',b)[0]
        if skip: f.seek(n,1); data=n
        else: data=f.read(n)
        if f.read(4)!=b: raise ValueError('invalid record boundary')
        return data
    while True:
        v=record()
        if v is None: break
        if v!=struct.pack('>i',5): raise ValueError('expected big endian WPS format v5')
        date,lead,src,field,units,desc,z,nx,ny,proj=struct.unpack('>24sf32s9s25s46sfiii',record())
        if not date.startswith(expected) or proj!=0: raise ValueError((date,proj))
        if len(sys.argv)>2 and (nx,ny)!=(2481,1201):
            raise ValueError((nx,ny))
        record(); record()
        if record(True)!=nx*ny*4: raise ValueError('bad grid length')
        counts[field.decode().strip()]+=1
        levels[field.decode().strip()].append(z)
print('Intermediate counts',dict(sorted(counts.items())))
errors=[]
for key in 'HGT PRESSURE TT SPECHUMD UU VV QC QR QI QS QG QNC QNI QNR'.split():
    vals=levels[key]
    if key in ('TT','SPECHUMD'): vals=[v for v in vals if v!=200100]
    if sorted(vals)!=list(range(1,66)):
        errors.append((key,'missing',sorted(set(range(1,66))-set(vals)),'count',len(vals)))
for prefix in ['SOILT','SOILM']:
    for cm in [0,1,4,10,30,60,100,160,300]:
        key=prefix+('%03d'%cm)
        if counts[key]!=1: errors.append((key,counts[key]))
if errors: raise ValueError(errors)
print('SPLIT_UNGRIB_PASS 14 x 65 atmospheric levels plus 18 soil fields')
