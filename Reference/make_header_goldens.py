#!/usr/bin/env python3
# Prints the codestream header bytes cjxl writes for 8-bit sRGB PNG inputs of
# each size, as Swift test goldens. Usage (libjxl a7a9c787 build):
#   python3 -I Reference/make_header_goldens.py Reference/build/cjxl <scratch-dir>
# Runs `cjxl <in.png> <out.jxl> -e 4 -d 1 --container=0`; PNG, not PNM, since
# cjxl's PNM reader signals perceptual intent (apng.cc:814 is relative).
import sys,zlib,struct,os,subprocess
cjxl,d=sys.argv[1],sys.argv[2]
class R:
    def __init__(s,b): s.b=b; s.o=0
    def r(s,n):
        v=0
        for i in range(n): v|=((s.b[s.o//8]>>(s.o%8))&1)<<i; s.o+=1
        return v
    def u32(s,dist):
        k=s.r(2); x=dist[k]
        return x if isinstance(x,int) else s.r(x[0])+x[1]
def png(w,h,gray):
    c=1 if gray else 3
    raw=b''.join(b'\0'+bytes(((x*7+y*13+k*50)%256) for x in range(w) for k in range(c)) for y in range(h))
    def ch(t,data): return struct.pack('>I',len(data))+t+data+struct.pack('>I',zlib.crc32(t+data)&0xffffffff)
    p=os.path.join(d,f"g{w}x{h}{'g' if gray else ''}.png")
    open(p,'wb').write(b'\x89PNG\r\n\x1a\n'+ch(b'IHDR',struct.pack('>IIBBBBB',w,h,8,0 if gray else 2,0,0,0))+ch(b'IDAT',zlib.compress(raw))+ch(b'IEND',b''))
    return p
SZ=[(9,1),(13,1),(18,1),(30,1)]
for w,h,g in [(600,600,0),(200,200,0),(512,512,0),(256,256,0),(264,264,0),(1200,1000,0),(1201,1000,0),(300,200,0),(1777,1000,0),(1778,1000,0),(320,256,0),(9,7,0),(2000,1000,0),(250,200,0),(248,8,0),(8,256,0),(10,8,0),(264,8,0),(252,8,0),(8,264,0),(64,64,1)]:
    p=png(w,h,g); subprocess.run([cjxl,p,p+'.jxl','-e','4','-d','1','--container=0','--quiet'],check=True)
    b=open(p+'.jxl','rb').read(); r=R(b); r.r(16)
    small=r.r(1); (r.r(5) if small else r.u32(SZ)); ratio=r.r(3)
    if ratio==0: (r.r(5) if small else r.u32(SZ))
    ad=r.r(1)
    if not ad:
        assert r.r(1)==0, 'extra_fields'; fp=r.r(1); r.u32([8,10,12,(6,1)]); r.r(1); r.u32([0,1,(4,2),(12,1)]); r.r(1)
        ce=r.r(1); assert not ce; r.r(1)
        en=lambda: r.u32([0,1,(4,2),(6,18)])
        cs=en(); wp=en(); (en() if cs==0 else None); gm=r.r(1); en(); en(); ext=r.r(2); assert ext==0
    td=r.r(1); assert td==1
    n=(r.o+7)//8; assert all(((b[n-1]>>i)&1)==0 for i in range(r.o%8 or 8, 8)) if r.o%8 else True
    print(f"({w}, {h}, {'true' if g else 'false'}, ratio={ratio}, small={small}): [{', '.join('0x%02X'%x for x in b[:n])}]")
