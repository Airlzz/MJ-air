"""普通话声音包：Kokoro-82M-v1.1-zh（Apache 2.0，hexgrad/Kokoro-82M-v1.1-zh）。
模型和环境放在 ThirdParty/Voice（不进仓库）；ThirdParty/Voice/k/bin/python Tools/voice/make_mandarin.py [包名…]
→ MahjongApp/Voice/<包名>/<台词编号>.m4a"""
import json, os, sys, subprocess, numpy as np, soundfile as sf, torch, re, tempfile
from kokoro import KModel, KPipeline
R=os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))); D=R+"/ThirdParty/Voice/kokoro-zh"; OUT=R+"/MahjongApp/Voice"; SR=24000
PACKS={"dashu":("zm_029",1.0),"xiaoge":("zm_058",1.12),"ajie":("zf_021",1.08),"meimei":("zf_092",1.05),"wenrou":("zf_006",1.0),"cixing":("zm_013",1.0),"shifu":("zm_034",.96)}
def segments(x):                       # 按停顿切开
    e=np.convolve(np.abs(x),np.ones(480)/480,"same"); on=e>max(.012,e.max()*.05); out=[]; i=0
    while i<len(x):
        if on[i]:
            j=i
            while j<len(x) and (on[j] or on[j:j+int(.09*SR)].any()): j+=1
            if j-i>.06*SR: out.append((i,j))
            i=j
        i+=1
    return out
def finish(x, path):
    x=x-x.mean(); n=int(.012*SR); x[:n]*=np.linspace(0,1,n); m=int(.05*SR); x[-m:]*=np.linspace(1,0,m)
    a=np.abs(x); r=np.sqrt((x[a>a.max()*.12]**2).mean()); x=np.tanh(x/r*.17*1.25)/1.25*1.0          # 响度统一，轻压限
    x=x/max(1,np.abs(x).max()/.95)
    with tempfile.NamedTemporaryFile(suffix=".wav") as t:
        sf.write(t.name,x,SR); subprocess.run(["ffmpeg","-v","error","-y","-i",t.name,"-ar","44100","-ac","1","-c:a","aac","-b:a","72k",path],check=True)
if __name__=="__main__":
    m=KModel(repo_id="hexgrad/Kokoro-82M-v1.1-zh",config=f"{D}/config.json",model=f"{D}/kokoro-v1_1-zh.pth").eval(); p=KPipeline(lang_code="z",repo_id="hexgrad/Kokoro-82M-v1.1-zh",model=m)
    lines=json.load(open(OUT+"/lines.json"))
    for name in sys.argv[1:] or PACKS:
        v,sp=PACKS[name]; voice=torch.load(f"{D}/voices/{v}.pt",weights_only=True); os.makedirs(f"{OUT}/{name}",exist_ok=True); dur={}
        say=lambda t: np.concatenate([r.audio.numpy() for r in p(t,voice=voice,speed=sp)])
        def last(core):                # 按模型给出的每个音的时长，切出句子里最后那一遍
            r=next(iter(p(f"我说，{core}，{core}！",voice=voice,speed=sp))); ps=r.phonemes; d=r.pred_dur.numpy(); x=r.audio.numpy()
            cut=[k for k,c in enumerate(ps) if c in ",，"][-1]; end=max(k for k,c in enumerate(ps) if c in "!！")
            t0=int(d[:cut+2].sum()*600); t1=int(d[:end+1].sum()*600); return x,max(0,t0-int(.01*SR)),min(len(x),t1+int(.04*SR))
        for l in lines:
            t=l["zh"]; core=re.sub(r"[，。！？]","",t)
            if len(core)<=3:           # 单独念一两个字容易含糊：放在句子里念，再切出来
                x,i,j=last(core); y=x[i:j]; e=np.convolve(np.abs(y),np.ones(240)/240,"same"); on=np.where(e>max(.008,e.max()*.045))[0]; i,j=i+on[0],i+on[-1]
            else: x=say(t); s=segments(x); i,j=s[0][0],s[-1][1]
            i=max(0,i-int(.015*SR)); j=min(len(x),j+int(.05*SR)); dur[l["k"]]=round((j-i)/SR,2); finish(x[i:j].copy(),f"{OUT}/{name}/{l['k']}.m4a")
        odd={k:d for k,d in dur.items() if k[0]=="t" and not .26<d<.95}
        print(name,v,"共",len(dur),"牌名时长 %.2f~%.2f"%(min(d for k,d in dur.items() if k[0]=="t"),max(d for k,d in dur.items() if k[0]=="t")),"异常",odd,flush=True)
