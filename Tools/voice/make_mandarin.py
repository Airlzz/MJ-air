"""普通话声音包：Kokoro-82M-v1.1-zh（Apache 2.0，hexgrad/Kokoro-82M-v1.1-zh）。
模型和环境放在 ThirdParty/Voice（不进仓库）。每句换几种念法，用系统离线听写逐条核对拼音，只留听得最准的一条。
  swiftc -O -parse-as-library Tools/voice/hear.swift -o /tmp/hear
  HEAR=/tmp/hear ThirdParty/Voice/k/bin/python Tools/voice/make_mandarin.py [包名…]   → MahjongApp/Voice/<包名>/<台词编号>.m4a
OUT=目录 可以先写到别处；ONLY=kong,hu 只做几句，RESUME=1 跳过已经有的，ALT=1 逐字断开念，VOICE=zf_004 个别句子借音色相近的声音。"""
import json, os, sys, subprocess, numpy as np, soundfile as sf, torch, re, tempfile
from kokoro import KModel, KPipeline
from pypinyin import pinyin, Style
R=os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))); D=R+"/ThirdParty/Voice/kokoro-zh"; SR=24000
OUT=os.environ.get("OUT") or R+"/MahjongApp/Voice"
PACKS={"dashu":("zm_031",.95),"xiaoge":("zm_053",1.06),"ajie":("zf_005",1.03),"meimei":("zf_017",1.0),"wenrou":("zf_001",.94),"cixing":("zm_013",.95),"shifu":("zm_034",.92)}   # 100 多个声音里咬字考试分数高的
# 自动注音会读错的，读音写死（数字是声调）
SAY={"杠":"ㄍㄤ4","红中杠":"ㄏ中2ㄓ中1ㄍㄤ4","赖子杠":"ㄌㄞ4ㄗㄭ5ㄍㄤ4","板板胡":"ㄅㄢ2ㄅㄢ3ㄏㄨ2","一万":"ㄧ2万4"}
WANT={"杠":"gang4","红中杠":"hong2 zhong1 gang4","赖子杠":"lai4 zi5 gang4","板板胡":"ban3 ban3 hu2","胡了":"hu2 le5","听牌了":"ting1 pai2 le5","幺鸡":"yao1 ji1"}
def syll(t): return ["gang4"] if t=="杠" else [y for c in re.split("(杠)",t) for y in (["gang4"] if c=="杠" else _syll(c))]
def _syll(t): return [p[0] if p[0][-1].isdigit() else p[0]+"5" for p in pinyin(t,style=Style.TONE3,neutral_tone_with_five=True) if re.match(r"^[a-zü]+[1-5]?$",p[0])]
def digits(t):                          # 听写会把“六万”写成 60,000
    t=re.sub(r"[ ,，。！？、.!?]","",t)
    def f(m):
        n=int(m.group()); c="零一二三四五六七八九"
        return c[n//10000]+"万" if n<100000 and n%10000==0 and n else "".join(c[int(x)] for x in m.group())
    return re.sub(r"\d+",f,t)
def score(core,heard):
    a=WANT[core].split() if core in WANT else syll(core); b=syll(digits(heard))
    if len(a)!=len(b): return -abs(len(a)-len(b))/len(a)
    return sum((x[:-1]==y[:-1])*(1 if x[-1]==y[-1] or "5" in x[-1]+y[-1] or {x[-1],y[-1]}=={"2","3"} else .6) for x,y in zip(a,b))/len(a)
def finish(x,path):
    x=x-x.mean(); n=int(.008*SR); x[:n]*=np.linspace(0,1,n); m=int(.04*SR); x[-m:]*=np.linspace(1,0,m)
    a=np.abs(x); r=np.sqrt((x[a>a.max()*.12]**2).mean()); x=x/r*.16; k=np.abs(x).max()          # 响度统一；只压尖峰，不整体失真
    if k>.95: x=np.where(np.abs(x)>.6,np.sign(x)*(.6+.35*np.tanh((np.abs(x)-.6)/.35)),x)
    with tempfile.NamedTemporaryFile(suffix=".wav") as t:
        sf.write(t.name,x,SR); subprocess.run(["ffmpeg","-v","error","-y","-i",t.name,"-ar","44100","-ac","1","-c:a","aac","-b:a","96k",path],check=True)
if __name__=="__main__":
    torch.set_num_threads(1)
    m=KModel(repo_id="hexgrad/Kokoro-82M-v1.1-zh",config=f"{D}/config.json",model=f"{D}/kokoro-v1_1-zh.pth").eval(); p=KPipeline(lang_code="z",repo_id="hexgrad/Kokoro-82M-v1.1-zh",model=False)
    ear=subprocess.Popen([os.environ["HEAR"]],stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True); tmp=tempfile.mkdtemp()
    def hear(x):
        f=tmp+"/a.wav"; z=np.zeros(int(.4*SR)); sf.write(f,np.concatenate([z,x,z]),SR); ear.stdin.write(f+"\n"); ear.stdin.flush(); return ear.stdout.readline().strip()
    lines=[l for l in json.load(open(R+"/MahjongApp/Voice/lines.json")) if not os.environ.get("ONLY") or l["k"] in os.environ["ONLY"].split(",")]
    HZ,FC="ㄏ中2ㄓ中1","ㄈㄚ1ㄘㄞ2"
    for name in sys.argv[1:] or PACKS:
        v,pace=PACKS[name]; v=os.environ.get("VOICE") or v; voice=torch.load(f"{D}/voices/{v}.pt",weights_only=True); os.makedirs(f"{OUT}/{name}",exist_ok=True); bad=[]
        def run(ps,sp):
            with torch.no_grad(): r=m(ps,voice[len(ps)-1],sp,return_output=True)
            return r.audio.numpy(),r.pred_dur.numpy()
        def trim(y,lead=.03,tail=.10):
            e=np.convolve(np.abs(y),np.ones(240)/240,"same"); on=np.where(e>max(.004,e.max()*.015))[0]; return y[max(0,on[0]-int(lead*SR)):on[-1]+int(tail*SR)]
        def quiet(x,at,r=.16):                              # 逗号附近最安静的地方下刀
            e=np.convolve(np.abs(x),np.ones(480)/480,"same"); i=max(0,int(at-r*SR)); j=min(len(x),int(at+r*SR)); return i+int(e[i:j].argmin())
        def word(head,g,tail,sp):                           # 夹在一串牌名中间念，咬字最清楚；再从两头的停顿切开
            ps=head+", "+g+", "+tail+"."; x,d=run(ps,sp); t=lambda k: d[:k+1].sum()*600       # 第 k 个字符之前的时刻（开头多一个占位）
            return trim(x[quiet(x,(t(len(head))+t(len(head)+2))/2):quiet(x,(t(len(head)+2+len(g))+t(len(head)+4+len(g)))/2)])
        gap=np.zeros(int(.16*SR)); hz=word("ㄆㄥ4",HZ,FC,pace); fc=word(HZ,FC,"ㄆㄥ4",pace)
        for l in lines:
            if os.environ.get("RESUME") and os.path.exists(f"{OUT}/{name}/{l['k']}.m4a"): continue
            core=re.sub(r"[，。！？]","",l["zh"]); short=len(core)<=4 and l["k"][:2]!="c_"; g=SAY.get(core) or p.g2p(core if short else l["zh"])[0]; best=None; tried=0
            if os.environ.get("ALT"): g=re.sub(r"(\d)/?(?=.)",r"\1/",g)      # 一个字一个字断开念
            def takes():
                if not short:
                    for sp in (1,.93,1.06,.86): yield trim(run(g,pace*sp)[0])
                    return
                for sp in (.94,.86,1.0,.8):
                    for h,t in ((HZ,FC),("ㄌ又4ㄊ要2",HZ),(g,g)): yield word(h,g,t,pace*sp)
            for x in takes():
                tried+=1
                if short:                                   # 单独一两个字谁都听不准：放回一串牌里听
                    k=hear(np.concatenate([hz,gap,x,gap,fc])); h=re.sub(r"[ ,，。！？、.!?]","",k); q=re.match(r"^(..)(.*?)(发财|发菜)$",h); h=q.group(2) if q else h; s=score(core,h)
                else: h=hear(x); s=score(core,h)
                if len(x)/SR<.16+.10*len(core): s-=.5       # 太短，多半切坏了
                if best is None or s>best[0]+.001: best=(s,x,h)
                if s>=.999: break
            finish(best[1].copy(),f"{OUT}/{name}/{l['k']}.m4a")
            if best[0]<.999: bad.append(f"{core}→{best[2]}({best[0]:.2f})")
            print(name,l["k"],core,best[2],f"{best[0]:.2f} 试{tried} {len(best[1])/SR:.2f}秒",flush=True)
        print("==",name,"没有完全听对：",bad,flush=True)
