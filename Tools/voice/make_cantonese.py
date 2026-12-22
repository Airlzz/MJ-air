"""粤语声音包：CosyVoice-300M-SFT（Apache 2.0，FunAudioLLM）。
ThirdParty/Voice/c/bin/python Tools/voice/make_cantonese.py [yue_f yue_m]  → MahjongApp/Voice/yue_*/<编号>.m4a"""
import json, os, sys, re, numpy as np, torch
R=os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))); V=R+"/ThirdParty/Voice"; sys.path[:0]=[V+"/cosy-code",V+"/cosy-code/third_party/Matcha-TTS"]
from cosyvoice.cli.cosyvoice import CosyVoice
import soundfile as sf, subprocess, tempfile
OUT=R+"/MahjongApp/Voice"; PACKS={"yue_f":"粤语女","yue_m":"中文男"}
cv=CosyVoice(V+"/cosy-sft",load_jit=False,load_trt=False,fp16=False); SR=cv.sample_rate; print("speakers",cv.list_available_spks(),SR,flush=True)
def trim(x):
    e=np.convolve(np.abs(x),np.ones(240)/240,"same"); on=np.where(e>max(.008,e.max()*.05))[0]; return x[max(0,on[0]-200):min(len(x),on[-1]+900)]
def finish(x,path):
    x=x-x.mean(); n=int(.012*SR); x[:n]*=np.linspace(0,1,n); m=int(.05*SR); x[-m:]*=np.linspace(1,0,m); a=np.abs(x); r=np.sqrt((x[a>a.max()*.12]**2).mean()); x=np.tanh(x/r*.17*1.25)/1.25; x=x/max(1,np.abs(x).max()/.95)
    with tempfile.NamedTemporaryFile(suffix=".wav") as t: sf.write(t.name,x,SR); subprocess.run(["ffmpeg","-v","error","-y","-i",t.name,"-ar","44100","-ac","1","-c:a","aac","-b:a","72k",path],check=True)
only=os.environ.get("ONLY","").split(",") if os.environ.get("ONLY") else None
for name in sys.argv[1:] or PACKS:
    os.makedirs(f"{OUT}/{name}",exist_ok=True); dur={}
    for l in json.load(open(OUT+"/lines.json")):
        if only and l["k"] not in only: continue
        t=l["yue"]; core=re.sub(r"[，。！？]","",t); want=.24*len(core)+.12; best=None
        for s in range(6 if len(core)<=3 else 2):          # 短词不稳：多念几遍，挑时长最接近正常语速的
            torch.manual_seed(s); np.random.seed(s)
            x=trim(np.concatenate([o["tts_speech"].numpy()[0] for o in cv.inference_sft("<|yue|>"+t,PACKS[name],stream=False,text_frontend=False)])); d=len(x)/SR; c=abs(d-want)/want
            if best is None or c<best[0]: best=(c,x,d)
            if c<.22: break
        dur[l["k"]]=round(best[2],2); finish(best[1].copy(),f"{OUT}/{name}/{l['k']}.m4a")
    print(name,"共",len(dur),{k:d for k,d in dur.items() if k[0]=="t" and not .26<d<1.1},flush=True)
