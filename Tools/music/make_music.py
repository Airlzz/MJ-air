"""背景音乐：全部自己写谱、自己合成（拨弦、电钢琴、箫、贝斯、轻打击），没有用任何采样，不涉及别人的版权。
ThirdParty/Voice/k/bin/python Tools/music/make_music.py → MahjongApp/Music/bgm_1..3.m4a"""
import numpy as np, os, subprocess, tempfile, sys
from scipy.signal import lfilter, butter, sosfilt, fftconvolve
import wave
SR=44100; R=os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))); OUT=os.environ.get("OUT") or R+"/MahjongApp/Music"
rng=np.random.default_rng(7)
hz=lambda n: 440*2**((n-69)/12)
def lp(x,f,o=2): return sosfilt(butter(o,f,"low",fs=SR,output="sos"),x)
def hp(x,f,o=2): return sosfilt(butter(o,f,"high",fs=SR,output="sos"),x)
def env(n,a,r): e=np.ones(n); a=int(a*SR); r=min(n-a,int(r*SR)); e[:a]=np.sin(np.linspace(0,np.pi/2,a))**2; e[n-r:]*=np.cos(np.linspace(0,np.pi/2,r))**2; return e
def zheng(n,sec,v):                         # 拨弦：噪声激励 + 梳状反馈，低音延音长
    f=hz(n); N=SR/f-.5; k=int(N); fr=N-k; L=int(sec*SR); x=np.zeros(L); b=rng.uniform(-1,1,k); b=lp(np.tile(b,3),1800+4200*v)[k:2*k]; b-=b.mean()
    x[:k]=b-np.roll(b,max(1,int(k*.18)))*.8                                        # 拨弦点
    g=.001**(1/(f*(3.6 if n<60 else 2.6))); a=np.zeros(k+3); a[0]=1; h=[(1-fr)*.5,.5,fr*.5]
    for i,c in enumerate(h): a[k+i]-=g*c
    y=lfilter([1],a,x); y=y/np.abs(y).max()*v; return hp(y,90)*env(L,.001,.25)
def keys(n,sec,v):                          # 电钢琴：调频，起音亮、马上变柔
    t=np.arange(int(sec*SR))/SR; f=hz(n); m=np.sin(2*np.pi*f*t)*(1.1*v*np.exp(-t/.35)+.12); b=np.sin(2*np.pi*f*14*t)*.03*np.exp(-t/.05)
    return (np.sin(2*np.pi*f*t+m)+b)*np.exp(-t/1.9)*v*env(len(t),.004,.3)*(1+.10*np.sin(2*np.pi*4.6*t))
def xiao(n,sec,v):                          # 箫：气声 + 慢慢出来的颤音
    t=np.arange(int(sec*SR))/SR; f=hz(n); vib=np.clip((t-.35)/.6,0,1)*.0045*np.sin(2*np.pi*5.0*t); sc=1-.018*np.exp(-t/.05); ph=2*np.pi*np.cumsum(f*(1+vib)*sc)/SR
    y=np.sin(ph)+.22*np.sin(2*ph)+.10*np.sin(3*ph)+.03*np.sin(4*ph); br=rng.normal(size=len(t)); br=hp(lp(br,f*3),f)*.10
    return (y+br)*v*env(len(t),.09,.16)*(1-.12*np.exp(-t/.2))
def pad(ns,sec,v):
    L=int(sec*SR); t=np.arange(L)/SR; y=np.zeros((2,L))
    for n in ns:
        for c in range(2):
            for d in (-.06,.05): 
                p=2*np.pi*hz(n+d*(1 if c else -1))*t+rng.uniform(0,6); y[c]+=np.sin(p)+.28*np.sin(2*p)+.10*np.sin(3*p)
    return y*v/len(ns)/2*env(L,min(1.2,sec*.3),min(1.4,sec*.35))
def bass(n,sec,v): t=np.arange(int(sec*SR))/SR; p=2*np.pi*hz(n)*t; return np.tanh(1.3*(np.sin(p)+.25*np.sin(2*p)))*np.exp(-t/1.6)*v*env(len(t),.012,.12)
def kick(v): t=np.arange(int(.22*SR))/SR; return np.sin(2*np.pi*(52*t+16*(1-np.exp(-t/.03))*.03*20/10))*np.exp(-t/.07)*v
def brush(v): n=int(.13*SR); return hp(rng.normal(size=n),5200)*np.exp(-np.arange(n)/SR/.028)*v*.5
def block(v): t=np.arange(int(.1*SR))/SR; return (np.sin(2*np.pi*820*t)+.4*np.sin(2*np.pi*1370*t))*np.exp(-t/.018)*v
class Mix:
    def __init__(s,sec): s.dry=np.zeros((2,int(sec*SR))); s.wet=np.zeros_like(s.dry)
    def add(s,at,x,pan=0,send=.3):
        i=int(max(0,at)*SR); x=np.stack([x*np.cos((pan+1)*np.pi/4),x*np.sin((pan+1)*np.pi/4)]) if x.ndim==1 else x; L=min(x.shape[1],s.dry.shape[1]-i)
        if L>0: s.dry[:,i:i+L]+=x[:,:L]; s.wet[:,i:i+L]+=x[:,:L]*send
    def out(s,path,fade=4):
        n=int(2.4*SR); t=np.arange(n)/SR; w=[]
        for c in range(2): ir=lp(hp(rng.normal(size=n),220),4200)*np.exp(-t/.55); ir[:int(.018*SR)]=0; ir/=np.sqrt((ir**2).sum()); w.append(fftconvolve(s.wet[c],ir)[:s.dry.shape[1]])
        y=lp(s.dry+np.array(w),9500,1); y=hp(y,45); f=int(fade*SR); y[:,-f:]*=np.cos(np.linspace(0,np.pi/2,f))**2; y[:,:int(.3*SR)]*=np.linspace(0,1,int(.3*SR))
        y*=.11/np.sqrt((y**2).mean()); y=np.tanh(y*1.1)/1.1; y*=min(1,.9/np.abs(y).max())
        with tempfile.NamedTemporaryFile(suffix=".wav") as t_:
            with wave.open(t_.name,"wb") as q: q.setnchannels(2); q.setsampwidth(2); q.setframerate(SR); q.writeframes((y.T*32767).astype("<i2").tobytes())
            subprocess.run(["ffmpeg","-v","error","-y","-i",t_.name,"-c:a","aac","-b:a","112k",path],check=True)
        print(os.path.basename(path),f"{y.shape[1]/SR:.0f}秒 峰值{np.abs(y).max():.2f}",flush=True)
hum=lambda k=.012: rng.normal()*k
def penta(root,d): o,i=divmod(d,5); return root+12*o+[0,2,4,7,9][i]
# 旋律写成（五声音阶第几个音, 几拍）；None 是歇着。每首四句：起、承、转、合。
def play(m,tune,t0,beat,root,inst,v,pan,send,ring=1.0,grace=.0):
    t=t0
    for d,l in tune:
        if d is not None:
            n=penta(root,d); a=t+hum(); w=v*rng.uniform(.82,1.05)
            if grace and l>=1.5 and rng.random()<grace: m.add(a-.075,inst(penta(root,d-1),.5,w*.5),pan,send)
            m.add(a,inst(n,l*beat*ring+(.9 if inst is zheng else .05),w),pan,send)
        t+=l*beat
    return t
def one():                                   # 茶馆午后：古筝 + 电钢琴
    beat=60/72; bar=4*beat; root=67; ch=[(43,[59,62,66,69]),(40,[59,62,64,67]),(36,[55,59,62,64]),(38,[57,60,64,66])]
    A=[(2,1.5),(3,.5),(4,1),(3,1),(2,1),(1,.5),(2,.5),(0,2),(1,1.5),(2,.5),(3,1),(2,1),(1,3),(None,1)]
    A2=[(2,1.5),(3,.5),(4,1),(5,1),(4,1),(3,.5),(4,.5),(2,2),(1,1),(2,.5),(1,.5),(0,1),(-1,1),(0,3),(None,1)]
    B=[(5,1.5),(4,.5),(5,1),(7,1),(6,1),(5,.5),(4,.5),(5,2),(4,1),(3,.5),(2,.5),(3,1),(4,1),(2,3),(None,1)]
    form=[None,A,A2,B,A2,None,A,A2]; m=Mix(len(form)*4*bar+5)
    for k,f in enumerate(form):
        for b in range(4):
            t=(k*4+b)*bar; lo,c=ch[b]; m.add(t,bass(lo,bar*.9,.30),0,.05); m.add(t,pad([c[0]-12]+c[:3],bar*1.15,.10),0,.4)
            for i,q in enumerate([0,1.5,2.5]):
                for n in (c if i==0 else c[1:]): m.add(t+q*beat+hum(.008),keys(n,1.8,.10 if i==0 else .07),-.25,.3)
            if f is None:
                for i,n in enumerate([c[0],c[2],c[3],c[0]+12,c[2]+12]): m.add(t+i*beat*.5+hum(),zheng(n,3,.20),.3,.4)
            elif b%2: m.add(t+3*beat,zheng(c[0],2.5,.12),.35,.4)
        if f: play(m,f,k*4*bar,beat,root,zheng,.42,.18,.38,1.6,.45)
    m.out(OUT+"/bgm_1.m4a")
def two():                                   # 慢慢打：松一点的节奏
    beat=60/82; bar=4*beat; sw=.06*beat; root=60; ch=[(45,[55,60,64,67]),(41,[57,60,64,67]),(36,[55,59,62,64]),(43,[55,59,62,64])]
    A=[(None,1),(4,1),(5,.5),(4,.5),(3,1),(2,2),(3,1),(None,1),(None,1),(2,1),(3,.5),(4,.5),(3,1),(1,3),(None,1)]
    B=[(None,1),(7,1),(6,.5),(5,.5),(4,1),(5,2),(4,1),(None,1),(None,1),(3,1),(4,.5),(3,.5),(2,1),(0,3),(None,1)]
    form=[None,A,B,None,A,B,A,B]; m=Mix(len(form)*4*bar+5)
    for k,f in enumerate(form):
        for b in range(4):
            t=(k*4+b)*bar; lo,c=ch[b]; m.add(t,bass(lo,beat*1.6,.34),0,.03); m.add(t+2.5*beat+sw,bass(lo+(7 if b%2 else 0),beat*1.2,.24),0,.03); m.add(t,pad(c[:3],bar*1.1,.07),0,.4)
            for q,g in ((0,.11),(1.5,.07),(3,.08)):
                for i,n in enumerate(c): m.add(t+q*beat+(sw if q==1.5 else 0)+i*.012,keys(n,1.7,g),-.2,.3)
            if k>0:
                for q in (0,2.5): m.add(t+q*beat+(sw if q%1 else 0),kick(.34),0,.02)
                for q in (1,3): m.add(t+q*beat+.008,brush(.22),.1,.2)
                for q in np.arange(0,4,.5): m.add(t+q*beat+(sw if q%1 else 0),brush(.055),.35,.1)
                if b==3: m.add(t+3.5*beat+sw,block(.07),-.4,.4)
        if f: play(m,f,k*4*bar,beat,root+12,zheng if k in(1,2,6,7) else keys,.34 if k in(1,2,6,7) else .24,.15,.35,1.5,.3)
    m.out(OUT+"/bgm_2.m4a")
def three():                                 # 月亮出来了：箫 + 古筝分解和弦
    beat=60/60; bar=4*beat; root=62; ch=[(38,[57,62,64,69]),(35,[59,62,66,71]),(43,[59,62,67,71]),(45,[57,61,64,69])]
    A=[(2,2),(3,1),(4,1),(3,3),(None,1),(4,1),(5,1),(4,1),(3,1),(1,3),(None,1)]
    B=[(5,2),(6,1),(5,1),(4,3),(None,1),(3,1),(4,1),(3,.5),(2,.5),(1,1),(0,3),(None,1)]
    form=[None,A,B,None,A,B]; m=Mix(len(form)*4*bar+6)
    for k,f in enumerate(form):
        for b in range(4):
            t=(k*4+b)*bar; lo,c=ch[b]; m.add(t,bass(lo,bar*.8,.24),0,.05); m.add(t,pad([c[0]-12]+c[:3],bar*1.25,.13),0,.5)
            for i,j in enumerate([0,1,2,3,2,1,2,1]): m.add(t+i*beat*.5+hum(.010),zheng(c[j],2.6,.20 if i==0 else .13),.3-.08*j,.4)
        if f: play(m,f,k*4*bar,beat,root+12,xiao,.17,-.12,.5,.98)
    m.out(OUT+"/bgm_3.m4a",5)
one(); two(); three()
