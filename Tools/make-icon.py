# LayerWeaver
# Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
#
# Turns the round paintings in Art/source into the in-game textures in Media/
# and the project page icons in Art/, and draws the leave icon.
#
#   python Tools/make-icon.py
#
# Needs Pillow and NumPy.
import os

import numpy as np
from PIL import Image, ImageDraw

# Painting, radius of its disc in 1024 px, textures to write with their size.
# The radius stays a little inside the edge, so no white rim is left.
PAINTINGS = (
    ("logo", 456, (("logo128", 128), ("logo64", 64))),
    ("horde", 507, (("iconhorde64", 64),)),
    ("alliance", 507, (("iconalliance64", 64),)),
    ("gear", 507, (("icongear64", 64),)),
)


def disc(name, radius):
    """The painting cut to its disc, on transparent ground."""
    im = Image.open(os.path.join("Art", "source", name + ".png")).convert("RGBA").resize((1024, 1024), Image.LANCZOS)
    mask = Image.new("L", (4096, 4096), 0)
    ImageDraw.Draw(mask).ellipse([2048 - radius * 4, 2048 - radius * 4, 2048 + radius * 4, 2048 + radius * 4], fill=255)
    im.putalpha(mask.resize((1024, 1024), Image.LANCZOS))
    return im.crop((512 - radius, 512 - radius, 512 + radius, 512 + radius))


f=np.float32
def norm(v): return v/np.maximum(np.linalg.norm(v,axis=-1,keepdims=True),1e-6)
rng=np.random.default_rng(7)
G=rng.random((32,32,32)).astype(f)
def noise(p):
    i=np.floor(p).astype(int)
    t=p-i
    t=t*t*(3-2*t)
    r=0
    for a in (0,1):
        for b in (0,1):
            for c in (0,1):
                w=(t[...,0] if a else 1-t[...,0])*(t[...,1] if b else 1-t[...,1])*(t[...,2] if c else 1-t[...,2])
                r=r+w*G[(i[...,0]+a)%32,(i[...,1]+b)%32,(i[...,2]+c)%32]
    return r
def fbm(p,o=4):
    s=0
    a=.5
    for _ in range(o):
        s=s+a*noise(p)
        p=p*2.03+11.3
        a*=.5
    return s
N=512
s=((np.arange(N)+.5)/N*2-1)*1.09
X,Yd=np.meshgrid(s,s)
Y=-Yd
def circ(x,y,r): return np.hypot(X-x,Y-y)-r
def box(x,y,w,h,r=0.,a=0.):
    c,k=np.cos(a),np.sin(a)
    u=(X-x)*c+(Y-y)*k
    v=-(X-x)*k+(Y-y)*c
    dx,dy=np.abs(u)-w+r,np.abs(v)-h+r
    return np.hypot(np.maximum(dx,0),np.maximum(dy,0))+np.minimum(np.maximum(dx,dy),0)-r
def poly(P):
    P=np.array(P,float)
    d=np.full(X.shape,9.)
    ins=np.zeros(X.shape,bool)
    for i in range(len(P)):
        a,b=P[i],P[(i+1)%len(P)]
        e=b-a
        wx,wy=X-a[0],Y-a[1]
        t=np.clip((wx*e[0]+wy*e[1])/(e@e),0,1)
        d=np.minimum(d,np.hypot(wx-e[0]*t,wy-e[1]*t))
        c=((a[1]>Y)!=(b[1]>Y))&(X<(b[0]-a[0])*(Y-a[1])/(b[1]-a[1]+1e-12)+a[0])
        ins^=c
    return np.where(ins,-d,d)
def U(*a): return np.minimum.reduce(a)
def I(*a): return np.maximum.reduce(a)
P3=np.stack([X*5,Y*5,X*0+1.7],-1).reshape(-1,3)
W=fbm(P3,5).reshape(N,N)
V2=fbm(P3*1.6+W.reshape(-1,1)*2.2+4,4).reshape(N,N)
def shade(d,kind,bev,z=.16):
    t=np.clip(-d/bev,0,1)
    h=np.sin(t*np.pi/2)*bev*z/.16*1.0
    gy,gx=np.gradient(h,2/N)
    n=norm(np.stack([-gx,gy,np.ones_like(h)*.55],-1))
    L=norm(np.array([-.5,.75,.6]))
    H=norm(L+np.array([0,0,1.]))
    dif=np.clip(n@L,0,1)
    sp=np.clip(n@H,0,1)
    up=n[...,1]
    if kind=='gold': dark,mid,hi=np.array([.16,.06,.015]),np.array([.93,.55,.12]),np.array([1.,.9,.58])
    elif kind=='red': dark,mid,hi=np.array([.14,.01,.01]),np.array([.90,.16,.09]),np.array([1.,.75,.6])
    else: dark,mid,hi=np.array([.01,.05,.20]),np.array([.10,.52,1.]),np.array([.8,.97,1.])
    c=dark+(mid-dark)*np.clip(.18+1.05*dif+.18*up,0,1.25)[...,None]
    if kind=='blue': c+=mid*(np.clip(1-np.abs(V2-.47)*12,0,1)**2*.8)[...,None]
    else: c*=(.74+.5*W)[...,None]
    c+=hi*(.75*sp**26)[...,None]
    return np.clip(c,0,1)
def comp(layers):
    im=np.zeros((N,N,3))
    al=np.zeros((N,N))
    aa=2/N
    for d,k,b in layers:
        o=np.clip(.5-(d-.045)/aa,0,1)[...,None]           # dark outline
        sh=np.clip(1-(d-.03)/.10,0,1)**2*.55
        a2=np.maximum(o[...,0],sh)
        im=im*(1-a2[...,None])
        al=al+(1-al)*a2
        m=np.clip(.5-d/aa,0,1)[...,None]
        im=im*(1-m)+shade(d,k,b)*m
        al=np.maximum(al,m[...,0])
    rgb=np.where(al[...,None]>1e-3,im/np.maximum(al[...,None],1e-3),0)
    return Image.fromarray((np.dstack([np.clip(rgb,0,1),al])*255).astype('uint8'),'RGBA')

# leave: a doorway with an arrow walking out of it
door=U(box(-.38,-.12,.44,.72,.04),I(circ(-.38,.40,.44),-(Y-.40)))
hole=U(box(-.38,-.22,.27,.76,.0),I(circ(-.38,.40,.27),-(Y-.40)))
arrow=U(box(.18,-.08,.42,.13,.02),poly([(.42,.34),(.92,-.08),(.42,-.50)]))
LEAVE=comp([(I(hole,-(Y+.80)),'blue',.2),(I(door,-hole),'gold',.09),(arrow,'red',.10)])


def tga(im, name, size):
    im.resize((size, size), Image.LANCZOS).save(os.path.join("Media", name + ".tga"))
    print("wrote", name)


def main():
    tga(LEAVE, "iconleave64", 64)
    for name, radius, textures in PAINTINGS:
        im = disc(name, radius)
        for texture, size in textures:
            tga(im, texture, size)
    page = disc("logo", 456)
    for size in (1024, 512, 400):
        page.resize((size, size), Image.LANCZOS).save(os.path.join("Art", "LayerWeaver-icon-%d.png" % size), optimize=True)


if __name__ == "__main__":
    os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
    main()
