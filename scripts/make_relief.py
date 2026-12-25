"""Builds Resources/Relief/*.png from public-domain elevation data.

Earth: NOAA NCEI ETOPO 2022, 60 arc-second ice surface, doi:10.25921/fd45-gt74.
Mars: MGS MOLA MEGDR megt90n000eb, NASA PDS Geosciences Node.
Moon: LRO LOLA GDR ldem_16, NASA PDS Geosciences Node.

Run it in a folder that holds ETOPO_2022_v1_60s_N90W180_surface.nc, megt90n000eb.img and ldem_16.img.
Needs numpy and h5py. Earth is 4096 by 2048 and the others are 2048 by 1024, 16-bit grey, metres plus 32768, row 0 at the north pole, column 0 at 180 W.
"""

import numpy as np, h5py, zlib, struct
def box(a,W=2048,H=1024):
    # area-average resample of an equirect grid (rows north to south, columns from 180 W)
    h,w=a.shape
    def axis(a,n,ax):
        m=a.shape[ax]; c=np.concatenate([np.zeros_like(np.take(a,[0],ax)),np.cumsum(a,axis=ax)],axis=ax)
        x=np.linspace(0,m,n+1); i=np.minimum(np.floor(x).astype(int),m); f=x-i; j=np.minimum(i+1,m)
        s=np.take(c,i,ax); e=np.take(c,j,ax); sh=[1,1]; sh[ax]=n+1; f=f.reshape(sh)
        v=s*(1-f)+e*f
        return np.diff(v,axis=ax)*n/m
    return axis(axis(a.astype(np.float64),H,0),W,1)
f=h5py.File('ETOPO_2022_v1_60s_N90W180_surface.nc'); z=f['z'][:]; lat=f['lat'][:]; lon=f['lon'][:]
if lat[0]<lat[-1]: z=z[::-1]
print('earth',z.shape,lon[0],z.min(),z.max())
earth=box(z,4096,2048)
m=np.fromfile('megt90n000eb.img','>i2').reshape(2880,5760).astype(float); m=np.roll(m,2880,1); mars=box(m)  # columns 0..360 E
l=np.fromfile('ldem_16.img','<i2').reshape(2880,5760).astype(float)*0.5; l=np.roll(l,2880,1); moon=box(l)
def at(a,la,lo):
    H,W=a.shape
    return a[int((90-la)/180*H)%H,int((lo+180)/360*W)%W]
print('everest',at(earth,27.99,86.93),'mariana',at(earth,11.3,142.2),'olympus',at(mars,18.65,226.2-360),'hellas',at(mars,-42,70),'valles',at(mars,-14,295-360),'SPA',at(moon,-55,-170),'imbrium',at(moon,35,-17),'tycho',at(moon,-43.3,-11.4),'tranq',at(moon,.67,23.47))
def paeth_png(a,name):
    H,W=a.shape
    a=np.clip(np.round(a)+32768,0,65535).astype('>u2'); raw=a.tobytes(); 
    b=np.frombuffer(raw,np.uint8).reshape(H,W*2).astype(int); up=np.vstack([np.zeros((1,W*2),int),b[:-1]]); left=np.hstack([np.zeros((H,2),int),b[:,:-2]]); ul=np.hstack([np.zeros((H,2),int),up[:,:-2]])
    p=left+up-ul; pa=abs(p-left); pb=abs(p-up); pc=abs(p-ul); pr=np.where((pa<=pb)&(pa<=pc),left,np.where(pb<=pc,up,ul))
    d=((b-pr)&255).astype(np.uint8); d=np.hstack([np.full((H,1),4,np.uint8),d]).tobytes()
    def ch(t,x): return struct.pack('>I',len(x))+t+x+struct.pack('>I',zlib.crc32(t+x)&0xffffffff)
    open(name,'wb').write(b'\x89PNG\r\n\x1a\n'+ch(b'IHDR',struct.pack('>IIBBBBB',W,H,16,0,0,0,0))+ch(b'IDAT',zlib.compress(d,9))+ch(b'IEND',b''))
for n,a in (('earth',earth),('mars',mars),('moon',moon)): paeth_png(a,n+'_relief.png'); print(n,a.min(),a.max())
