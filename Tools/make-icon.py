# LayerWeaver
# Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
#
# Draws the LayerWeaver logo and the swap, leave and options icons.
#
#   python Tools/make-icon.py          in-game textures, into Media/
#   python Tools/make-icon.py --page   also the project page icons, into Art/
#
# The logo is a small 3D scene (three framed crystal layers with a thread
# around them), traced ray by ray. The page icons take several minutes.
# Needs Pillow and NumPy.
import os
import sys

import numpy as np
from PIL import Image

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
def smin(a,b,k):
    h=np.clip(.5+.5*(b-a)/k,0,1)
    return b*(1-h)+a*h-k*h*(1-h)
def rbox(q,b,r):
    d=np.abs(q)-(np.array(b,f)-r)
    return np.linalg.norm(np.maximum(d,0),axis=-1)+np.minimum(d.max(-1),0)-r
# Heights of the layers. The small logo has two, or it blurs at 20 px.
BIG,SMALL=(.66,0.,-.66),(.40,-.42)
HEIGHTS=BIG
C=[np.array(c,f) for c in ((.10,.52,.95),(.10,.26,.86),(.36,.12,.80))]
def frame(q):
    # square gold rim: outer box minus inner opening
    outer=rbox(q,(1.,.085,1.),.045)
    inner=np.maximum(np.abs(q[...,0]),np.abs(q[...,2]))-.80
    return np.maximum(outer,-inner)-.008
def curve():
    # climbs around the outside of the stack on a rounded square
    n=700
    t=np.linspace(0,1,n)
    a=2*np.pi*(1.62*t)+np.radians(118)
    c,sn=np.cos(a),np.sin(a)
    k=5.
    r=1.13/(np.abs(c)**k+np.abs(sn)**k)**(1/k)
    y=-.95+1.98*t
    q=np.stack([r*c,y,r*sn],-1)
    h=np.sqrt(.5)
    return np.stack([(q[:,0]+q[:,2])*h,q[:,1],(q[:,2]-q[:,0])*h],-1).astype(f)
PTS=curve()
TAP=(.052*np.clip(np.minimum(np.linspace(0,1,700),np.linspace(1,0,700))*7,.18,1)**.7).astype(f)
STEP=14
def thread(p):
    # nearest of every 14th point first, then its neighbours
    out=np.empty(p.shape[0],f)
    co=PTS[::STEP]
    off=np.arange(-STEP,STEP+1)
    for s in range(0,len(p),40000):
        q=p[s:s+40000]
        k=((q[:,None,:]-co[None])**2).sum(-1).argmin(1)*STEP
        j=np.clip(k[:,None]+off[None],0,len(PTS)-1)
        out[s:s+40000]=(np.sqrt(((q[:,None,:]-PTS[j])**2).sum(-1))-TAP[j]).min(1)
    return out
S=np.sqrt(.5).astype(f)
def rot(p): return np.stack([(p[...,0]-p[...,2])*S,p[...,1],(p[...,0]+p[...,2])*S],-1)
def scene(p):
    q=rot(p)
    best=np.full(p.shape[0],9.,f)
    mid=np.zeros(p.shape[0],int)
    for k,y in enumerate(HEIGHTS):
        c=q-np.array([0,y,0],f)
        a=frame(c)
        b=rbox(c,(.82,.045,.82),.01)
        # corner studs
        cc=np.abs(c)
        st=np.linalg.norm(np.stack([cc[...,0]-.9,(c[...,1]-.07)*1.2,cc[...,2]-.9],-1),axis=-1)-.115
        a=smin(a,st,.03)
        m=a<best
        best=np.where(m,a,best)
        mid=np.where(m,1,mid)
        m=b<best
        best=np.where(m,b,best)
        mid=np.where(m,2+k,mid)
    return best,mid
def trace(N,heights=BIG,thr=True):
    global HEIGHTS
    HEIGHTS=heights
    el=np.radians(33)
    fw=np.array([0,-np.sin(el),-np.cos(el)],f)
    up=np.array([0,np.cos(el),-np.sin(el)],f)
    rt=np.array([1,0,0],f)
    s=(np.arange(N)+.5)/N*2-1
    X,Yy=np.meshgrid(s,-s)
    ext=1.60
    o=(X[...,None]*rt+Yy[...,None]*up)*ext-fw*4
    o=o.reshape(-1,3).astype(f)
    n=len(o)
    t=np.full(n,2.,f)
    glow=np.zeros(n,f)
    act=np.ones(n,bool)
    hit=np.zeros(n,bool)
    mat=np.zeros(n,int)
    for it in range(90):
        i=np.nonzero(act)[0]
        if not len(i): break
        p=o[i]+fw*t[i,None]
        d,m=scene(p)
        if thr:
            th=thread(p)
            step0=np.minimum(d,th)
            glow[i]+=np.exp(-np.maximum(th,0)*10)*np.minimum(np.maximum(step0,.01),.12)
            m=np.where(th<d,9,m)
            d=step0
        h=d<.002
        hit[i[h]]=True
        mat[i[h]]=m[h]
        act[i[h]]=False
        t[i]+=np.where(h,0,np.minimum(d*.9,.12))
        act[i[t[i]>7]]=False
    img=np.zeros((n,3),f)
    al=np.zeros(n,f)
    i=np.nonzero(hit)[0]
    p=o[i]+fw*t[i,None]
    e=.004
    def D(q): return scene(q)[0]
    nr=norm(np.stack([D(p+np.eye(3,dtype=f)[k]*e)-D(p-np.eye(3,dtype=f)[k]*e) for k in range(3)],-1))
    ao=np.clip(1-sum((h-D(p+nr*h))*w for h,w in ((.06,2.2),(.16,1.3),(.34,.7))),.12,1)
    L=norm(np.array([-.55,1.,.55],f))
    H=norm(L-fw)
    L2=norm(np.array([.8,.15,.5],f))
    sh=np.ones(len(p),f)
    tt=np.full(len(p),.04,f)
    for _ in range(26):
        d=D(p+L*tt[:,None])
        sh=np.minimum(sh,np.clip(9*d/tt,0,1))
        tt+=np.clip(d,.03,.15)
    dif=np.clip(nr@L,0,1)*sh
    sp=np.clip(nr@H,0,1)
    rim=np.clip(1+nr@fw,0,1)
    ref=fw-2*(nr@fw)[:,None]*nr
    env=np.clip(.5+.5*ref[:,1],0,1)
    band=np.exp(-((ref[:,1]-.25)/.16)**2)
    q=rot(p)
    wear=fbm(p*9)
    tl=np.exp(-np.maximum(thread(p),0)*4.2) if thr else np.zeros(len(p),f)
    M=mat[i]
    col=np.zeros((len(p),3),f)
    g=M==1
    gold=np.array([.90,.47,.07],f)
    dark=np.array([.13,.05,.015],f)
    gb=dark+(gold-dark)*np.clip(.04+.80*dif+.34*env*ao,0,1.2)[:,None]
    gb=gb*(.72+.5*wear)[:,None]+np.array([1.,.86,.5],f)*(.9*sp**38*sh+.42*band*ao+.10*np.clip(nr@L2,0,1))[:,None]
    col=np.where(g[:,None],gb*(.35+.65*ao)[:,None],col)
    for k in range(len(HEIGHTS)):
        tint=C[k if len(HEIGHTS)==3 else 2*k]  # the small logo skips the middle color
        m=M==2+k
        pp=q*np.array([2.6,1,2.6],f)+k*7.
        v=fbm(pp,5)
        v2=fbm(pp*2.3+v[:,None]*2.4,4)
        vein=np.clip(1-np.abs(v2-.47)*13,0,1)**2
        edge=np.maximum(np.abs(q[:,0]),np.abs(q[:,2]))
        base=tint*(.05+.55*v**1.5+.40*dif)[:,None]*(.45+.55*ao)[:,None]
        base+=tint*(.55*vein)[:,None]+np.array([.8,.95,1.],f)*(.45*vein**3+.55*sp**60*sh)[:,None]
        base+=tint*(.35*np.clip((edge-.45)/.35,0,1)**2)[:,None]
        col=np.where(m[:,None],base,col)
    TG=np.array([.35,.85,1.],f)
    col+=TG*(tl**2.2*np.where(g,.34,.7))[:,None]
    if thr:
        m=M==9
        core=np.clip(-(nr@fw),0,1)
        col=np.where(m[:,None],np.array([1.5,2.3,2.8],f)*(.55+.9*core[:,None]**2),col)
    img[i]=col
    al[i]=1
    gl=(TG*(glow*1.1)[:,None])
    img=img+gl
    img=1-np.exp(-img*1.25)
    img=np.clip(img,0,1)**(1/1.12)
    a=np.clip(al+glow*1.1,0,1)
    return Image.fromarray((np.dstack([img.reshape(N,N,3),a.reshape(N,N)])*255).astype('uint8'),'RGBA')

def badge(e,N,scale):
    """The logo on a night sky, for square and round frames."""
    s=(np.arange(N)+.5)/N*2-1
    X,Y=np.meshgrid(s,s)
    r=np.hypot(X,Y)
    p=np.stack([X*2.4,Y*2.4,X*0+3.3],-1).reshape(-1,3)
    n=fbm(p,5).reshape(N,N)
    n2=fbm(p*1.9+5,5).reshape(N,N)
    g=np.exp(-(r/.85)**2)
    im=np.array([.035,.045,.095])+np.array([.10,.20,.46])*(2.9*g*n**1.4)[...,None]+np.array([.30,.10,.46])*(3.4*g*np.clip(n2-.36,0,1))[...,None]
    im*=np.clip(1.1-.5*r**2.4,.25,1)[...,None]
    im=Image.fromarray((np.clip(im,0,1)*255).astype('uint8')).convert('RGBA')
    w=int(N*scale)
    o=(N-w)//2
    im.alpha_composite(e.resize((w,w),3),(o,o))
    return im

N=512
ICONS={}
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

def pol(r,a):
    a=np.radians(a)
    return (r*np.cos(a),r*np.sin(a))
# swap: two arrows chasing each other round a crystal
ang=np.degrees(np.arctan2(Y,X))
def arc(a0,a1):
    # ring piece from a0 counterclockwise to a1, with an arrow head at a1
    R,w=.62,.135
    span=(a1-a0)%360
    rel=(ang-a0)%360
    ring=np.abs(np.hypot(X,Y)-R)-w
    mid=(rel-span/2)*np.pi/180*R
    ring=I(ring,np.abs(mid)-span/2*np.pi/180*R)
    head=poly([pol(R+.33,a1-3),pol(R-.33,a1-3),pol(R*1.02,a1+47)])
    return U(ring,head)
gem=poly([(0,.30),(.30,0),(0,-.30),(-.30,0)])-.02
ICONS['iconswap']=comp([(U(arc(12,132),arc(192,312)),'gold',.10),(gem,'blue',.14)])
# leave: a doorway with an arrow walking out of it
door=U(box(-.38,-.12,.44,.72,.04),I(circ(-.38,.40,.44),-(Y-.40)))
hole=U(box(-.38,-.22,.27,.76,.0),I(circ(-.38,.40,.27),-(Y-.40)))
arrow=U(box(.18,-.08,.42,.13,.02),poly([(.42,.34),(.92,-.08),(.42,-.50)]))
ICONS['iconleave']=comp([(I(hole,-(Y+.80)),'blue',.2),(I(door,-hole),'gold',.09),(arrow,'red',.10)])
# options: a gear with a crystal hub
r=np.hypot(X,Y)
th=np.arctan2(Y,X)
k=np.cos(8*th)
prof=.70+.17*np.clip(k*2.6,-1,1)
gear=I((r-prof)*.8,-(r-.30))
hub=circ(0,0,.24)
ICONS['icongear']=comp([(gear,'gold',.10),(hub,'blue',.14)])

def tga(im,name,size):
    im.resize((size,size),3).save(os.path.join('Media',name+'.tga'))
    print('wrote',name)

def main():
    os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)),'..'))
    for name,im in ICONS.items(): tga(im,name+'64',64)
    tga(badge(trace(512),512,.74),'logo128',128)
    tga(trace(512,SMALL),'logo64',64)
    if '--page' in sys.argv:
        page=badge(trace(2048),2048,.88)
        for size in (1024,512,400):
            page.resize((size,size),3).save(os.path.join('Art','LayerWeaver-icon-%d.png'%size),optimize=True)
            print('wrote',size)

if __name__=='__main__': main()
