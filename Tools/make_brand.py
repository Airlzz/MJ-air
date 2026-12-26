"""图标、开场短片、大厅插画、单张牌。需要 Blender 和系统字体“魏碑-繁”“兰亭黑-简 特黑”。
blender -b -P Tools/make_brand.py -- A 图标.png 1024 160              图标
blender -b -P Tools/make_brand.py -- T中 foe_0.png 480 96             透明底单张牌（T萬、T發 同理）
blender -b -P Tools/make_brand.py -- Kt art_table.png 704 64          大厅插画（Kf 好友、Km 玩法 用 416）
EV=1 blender -b -P Tools/make_brand.py -- P1-240 帧文件夹/ 1440 48     开场每一帧，已有的会跳过
ffmpeg -framerate 60 -i 帧文件夹/%04d.png -vf "eq=contrast=1.07:brightness=0.015:saturation=1.22:gamma=1.06" -c:v libx265 -crf 18 -pix_fmt yuv420p -tag:v hvc1 -an MahjongApp/UI/opening.mp4
开场的字要先从兰亭黑合集里拆出特黑一款，存成脚本旁边的 title.ttf（苹果的字体，不进仓库）。"""
import bpy,sys,math
from mathutils import Vector
kind,out,res,smp=sys.argv[-4],sys.argv[-3],int(sys.argv[-2]),int(sys.argv[-1])
bpy.ops.wm.read_factory_settings(use_empty=True)
sc=bpy.context.scene; sc.render.engine='CYCLES'; sc.cycles.samples=smp; sc.cycles.use_denoising=True
try:
    p=bpy.context.preferences.addons['cycles'].preferences; p.compute_device_type='METAL'; p.get_devices(); [setattr(d,'use',True) for d in p.devices]; sc.cycles.device='GPU'; print('DEV',p.compute_device_type,[(d.name,d.type,d.use) for d in p.devices])
except Exception as e: print(e)
sc.render.resolution_x=sc.render.resolution_y=res; sc.view_settings.view_transform='Standard'
import glob,os
FONT=next(iter(glob.glob('/System/Library/AssetsV2/com_apple_MobileAsset_Font*/*/AssetData/WeibeiTC-Bold.otf')))
FO=bpy.data.fonts.load(FONT)
def mat(n,c,rough=.3,coat=0,metal=0,sss=0,emit=0):
    m=bpy.data.materials.new(n); m.use_nodes=True; b=m.node_tree.nodes['Principled BSDF']; I=b.inputs
    I['Base Color'].default_value=(*c,1); I['Roughness'].default_value=rough; I['Metallic'].default_value=metal; I['Coat Weight'].default_value=coat; I['Coat Roughness'].default_value=.06
    if sss: I['Subsurface Weight'].default_value=sss; I['Subsurface Radius'].default_value=(.12,.08,.05); I['Subsurface Scale'].default_value=.6
    if emit: I['Emission Color'].default_value=(*c,1); I['Emission Strength'].default_value=emit
    return m
ivory=mat('ivory',(.93,.88,.77),.22,.7,0,.25); jade=mat('jade',(.0,.22,.12),.16,.9,0,.1); red=mat('red',(.72,.012,.008),.3,.5); blue=mat('blue',(.01,.07,.38),.3,.5); green=mat('green',(.0,.24,.09),.3,.5)
SZ={'中':1.95,'發':1.6,'萬':1.6}
W,H,D=1.5,2.0,1.02
def box(w,h,z0,z1,m,bev=.17):
    bpy.ops.mesh.primitive_cube_add(size=1); o=bpy.context.object; o.scale=(w,h,z1-z0); o.location=(0,0,(z0+z1)/2); bpy.ops.object.transform_apply(location=True,scale=True)
    b=o.modifiers.new('b','BEVEL'); b.width=bev; b.segments=12; b.limit_method='ANGLE'; o.data.materials.append(m); bpy.ops.object.shade_smooth(); return o
def text(ch,size,m):
    c=bpy.data.curves.new('t','FONT'); c.body=ch; c.font=FO; c.size=size; c.extrude=.012; c.bevel_depth=.022; c.bevel_resolution=4; c.align_x='CENTER'; c.align_y='CENTER'; c.materials.append(m)
    o=bpy.data.objects.new('t',c); sc.collection.objects.link(o); bpy.context.view_layer.update()
    b=[Vector(v) for v in o.bound_box]; e=bpy.data.objects.new('te',None); sc.collection.objects.link(e); o.parent=e
    o.location=(-(min(v.x for v in b)+max(v.x for v in b))/2,-(min(v.y for v in b)+max(v.y for v in b))/2,0); return e
def ring(r,m,x,y):
    out=[]
    for rr,t in ((r,.055),(r*.42,.06)):
        bpy.ops.mesh.primitive_torus_add(major_radius=rr,minor_radius=t,major_segments=64,minor_segments=16,location=(x,y,D/2-.035)); o=bpy.context.object; bpy.ops.object.shade_smooth(); o.data.materials.append(m); out.append(o)
    return out
def tile(face,loc,rot,s=1):
    e=bpy.data.objects.new('tile',None); sc.collection.objects.link(e)
    body=box(W,H,-D/2+.30,D/2,ivory); back=box(W,H,-D/2,-D/2+.42,jade); parts=[body,back]
    if face and face!='3':
        g=text(face,SZ.get(face,1.5),green if face=='發' else red); g.location=(0,0,D/2-.012); parts.append(g)
    if face=='3':
        for x,y,m in ((-.34,.58,blue),(0,0,red),(.34,-.58,green)): parts+=ring(.29,m,x,y)
    for p in parts: p.parent=e
    e.location=loc; e.rotation_euler=[math.radians(a) for a in rot]; e.scale=(s,s,s); return e
def area(loc,at,size,power,col=(1,1,1)):
    l=bpy.data.lights.new('a','AREA'); l.size=size; l.energy=power; l.color=col; o=bpy.data.objects.new('a',l); o.location=loc; o.rotation_euler=(Vector(at)-Vector(loc)).to_track_quat('-Z','Y').to_euler(); sc.collection.objects.link(o)
def world(c,s=1):
    w=bpy.data.worlds.new('w'); sc.world=w; w.use_nodes=True; w.node_tree.nodes['Background'].inputs[0].default_value=(*c,1); w.node_tree.nodes['Background'].inputs[1].default_value=s
def wall(c,z=-1.6,r=.6):
    bpy.ops.mesh.primitive_plane_add(size=60,location=(0,0,z)); bpy.context.object.data.materials.append(mat('wall',c,r))
def cam(loc,at,lens=70):
    c=bpy.data.cameras.new('c'); c.lens=lens; o=bpy.data.objects.new('c',c); o.location=(at[0],at[1],loc[2]); sc.collection.objects.link(o); sc.camera=o
if kind=='A':      # 朱红底，一张大“中”
    world((1,.9,.85),.35); wall((.78,.02,.012)); tile('中',(0,.02,0),(-20,24,-9),1.02)
    area((-4,5,6),(0,0,0),3,520,(1,.96,.9)); area((5,1,3),(0,0,0),2.5,160,(1,.75,.6)); cam((0,0,8.6),(.03,-.02,0),112)
if kind=='B':      # 黑场三张牌，逆光金边
    world((.05,.07,.07),.4); wall((.006,.028,.022),-3.2,.5)
    tile('發',(-1.42,.06,-.75),(-6,20,7),.94); tile('萬',(1.42,.06,-.75),(-6,-20,-7),.94); tile('中',(0,-.06,.55),(-8,0,0),1.05)
    area((0,5,-1.5),(0,0,0),4,520,(1,.68,.28)); area((-4,3,6),(0,0,0),3,300,(1,.95,.88)); area((5,-1,4),(0,0,0),3,90,(.5,.9,.8)); cam((0,0,10),(0,-.03,0),88)
if kind=='C':      # 三筒：三只圆眼
    world((1,.95,.85),.45); wall((1.0,.50,.02)); tile('3',(0,0,0),(-16,-20,8),1.04)
    area((-4,5,6),(0,0,0),3,480,(1,.97,.92)); area((5,1,3),(0,0,0),2.5,140,(1,.8,.5)); cam((0,0,8.6),(-.02,-.02,0),110)
if kind.startswith('T'):      # 片头和主页用的单张牌，透明底
    sc.render.film_transparent=True; sc.render.resolution_x=res; sc.render.resolution_y=res*4//3; world((1,.97,.92),.4)
    tile(kind[1],(0,0,0),(-7,13,0),1); area((-4,5,6),(0,0,0),3,480,(1,.96,.9)); area((5,1,3),(0,0,0),2.5,130,(1,.85,.7)); cam((0,0,9),(-.03,0,0),90); sc.camera.data.sensor_fit='VERTICAL'; sc.camera.data.sensor_height=24
if kind.startswith('K'):      # 大厅卡片上的插画，透明底：Kt 上桌、Kf 好友、Km 玩法
    sc.render.film_transparent=True; w_,h_={'t':(176,158),'f':(104,78),'m':(104,78)}[kind[1]]; sc.render.resolution_x=res; sc.render.resolution_y=res*h_//w_; world((1,.95,.88),.45)
    SZ.update({'東':1.5,'南':1.5,'西':1.5,'北':1.5,'朋':1.5,'友':1.5})
    if kind[1]=='t':
        tile('發',(-1.25,.55,-1.6),(-16,30,24),.88); tile('東',(1.35,.62,-1.7),(-12,-32,-22),.86); tile('中',(.05,-.25,0),(-20,16,-8),1.12); cam((0,0,12),(0,.05,0),88)
        ge=mat('gd',(1,.55,.12),.3,emit=1.0)
        import random; random.seed(4)
        for n in range(26):
            an=random.uniform(0,6.28); r_=random.uniform(1.7,2.5); bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=2,radius=random.choice([.02,.03,.045]),location=(math.cos(an)*r_,math.sin(an)*r_*.9,random.uniform(-1,1))); bpy.context.object.data.materials.append(ge)
    if kind[1]=='f': tile('朋',(-.88,.0,0),(-14,22,10),1); tile('友',(.88,-.05,.05),(-4,-12,-10),1); cam((0,0,12),(0,0,0),86)
    if kind[1]=='m':
        for i,c in enumerate('東中北'): u=i-1; tile(c,(u*1.16,-.16*u*u+.05,-.8*abs(u)),(-8,-10*u,-13*u),.96)
        cam((0,0,12),(0,-.05,0),84)
    area((-4,5,6),(0,0,0),3,520,(1,.96,.9)); area((5,1,3),(0,0,0),2.5,190,(1,.80,.55)); area((0,-5,3),(0,0,0),3,120,(1,.7,.4))
    sc.render.filepath=out; bpy.ops.render.render(write_still=True); raise SystemExit(0)
if kind.startswith('P'):      # 开场“上桌”：P起始帧-结束帧[-步长]
    import random
    random.seed(11); FPS=60; END=240; HIT=1.92
    sc.render.resolution_x=res; sc.render.resolution_y=int(res*.46)//2*2; sc.render.fps=FPS; sc.frame_start=1; sc.frame_end=END
    sc.render.use_motion_blur=True; sc.render.motion_blur_shutter=.45; sc.cycles.max_bounces=6; sc.cycles.sample_clamp_indirect=4; sc.render.use_persistent_data=True; sc.cycles.diffuse_bounces=2; sc.cycles.glossy_bounces=3; sc.cycles.use_adaptive_sampling=True; sc.cycles.adaptive_threshold=.05
    R=math.radians
    def io(t): t=max(0,min(1,t)); return t*t*(3-2*t)
    def out3(t): t=max(0,min(1,t)); return 1-(1-t)**3
    def back(t,c=1.3): t=max(0,min(1,t)); return 1+(c+1)*(t-1)**3+c*(t-1)**2
    def curve(o,p,fn):
        for f in range(1,END+1): setattr(o,p,fn(f/FPS)); o.keyframe_insert(p,frame=f)
    def lamp(loc,at,size,col,fn):
        area(loc,at,size,0,col); o=sc.objects[-1]
        for f in range(1,END+1): o.data.energy=max(0,fn(f/FPS)); o.data.keyframe_insert('energy',frame=f)
        return o
    # 只给反光用的环境：金字和牌的漆面才有东西可照
    w=bpy.data.worlds.new('w'); sc.world=w; w.use_nodes=True; nt=w.node_tree; bg=nt.nodes['Background']; bg.inputs[0].default_value=(0,0,0,1)
    b2=nt.nodes.new('ShaderNodeBackground'); gr=nt.nodes.new('ShaderNodeTexGradient'); mp=nt.nodes.new('ShaderNodeMapping'); tc=nt.nodes.new('ShaderNodeTexCoord'); rp=nt.nodes.new('ShaderNodeValToRGB'); lp=nt.nodes.new('ShaderNodeLightPath'); mx=nt.nodes.new('ShaderNodeMixShader')
    mp.inputs['Rotation'].default_value=(0,R(90),0); e=rp.color_ramp.elements; e[0].color=(.01,.03,.02,1); e[0].position=.42; e[1].color=(1,.80,.50,1); e[1].position=.72; b2.inputs[1].default_value=.75
    for a,b in ((tc.outputs['Generated'],mp.inputs[0]),(mp.outputs[0],gr.inputs[0]),(gr.outputs[0],rp.inputs[0]),(rp.outputs[0],b2.inputs[0]),(lp.outputs['Is Glossy Ray'],mx.inputs[0]),(bg.outputs[0],mx.inputs[1]),(b2.outputs[0],mx.inputs[2]),(mx.outputs[0],nt.nodes['World Output'].inputs[0])): nt.links.new(a,b)
    # 台呢：细绒
    bpy.ops.mesh.primitive_plane_add(size=80); felt=bpy.context.object; m=mat('felt',(.002,.070,.038),.95); I=m.node_tree; pb=I.nodes['Principled BSDF']; pb.inputs['Sheen Weight'].default_value=.05; pb.inputs['Sheen Roughness'].default_value=.5
    no=I.nodes.new('ShaderNodeTexNoise'); no.inputs['Scale'].default_value=900; no.inputs['Detail'].default_value=3; bu=I.nodes.new('ShaderNodeBump'); bu.inputs['Strength'].default_value=.55; bu.inputs['Distance'].default_value=.03; I.links.new(no.outputs[0],bu.inputs['Height']); I.links.new(bu.outputs[0],pb.inputs['Normal']); felt.data.materials.append(m)
    # 桌上散着的牌：面朝上，被拍得跳起来
    SZ.update({'東':1.5,'南':1.5,'北':1.5,'發':1.55,'萬':1.5,'九':1.5})
    lay=[('東',-4.9,-1.7,14),('3',-6.0,.9,-8),('發',-4.1,1.0,22),('北',-7.3,-1.0,-16),('萬',4.1,1.0,-18),('3',6.1,.8,12),('南',5.0,-1.7,-9),('中',7.4,-.9,24),('九',-8.0,1.6,9)]
    for k,(c,x,y,a) in enumerate(lay):
        o=tile(c,(x,y,D/2),(0,0,a),1); d=math.hypot(x,y); t0=HIT+d*.022; h=max(.08,.62-.07*d); T=.34; tw=random.uniform(-7,7)
        def hop(t,t0=t0,h=h,T=T): u=(t-t0)/T; return 4*h*u*(1-u) if 0<u<1 else (4*h*.12*((u-1)/.45)*(1-(u-1)/.45) if 1<u<1.45 else 0)
        curve(o,'location',lambda t,x=x,y=y,hop=hop:(x+.10*(x/d)*io((t-t0)/T),y+.10*(y/d)*io((t-t0)/T),D/2+hop(t)))
        curve(o,'rotation_euler',lambda t,a=a,hop=hop,tw=tw:(R(hop(t)*tw),R(hop(t)*-tw*.8),R(a+tw*.5*io((t-t0)/T))))
    # 后面一道牌墙
    for i in range(-5,6):
        for j in (0,1):
            o=tile('',(i*1.56,4.3,D/2+j*D),(180,0,0),1)
    # 主角：从天上翻着下来，拍在桌上，晃两下站稳
    a=tile('中',(0,0,0),(90,0,0),1.0)
    def fall(t): u=max(0,min(1,(t-1.34)/(HIT-1.34))); return u
    curve(a,'location',lambda t:(0,.0,H/2+8.5*(1-fall(t)**1.7)))
    def wob(t): u=t-HIT; return 0 if u<0 else 5.5*math.exp(-6.5*u)*math.sin(26*u)
    curve(a,'rotation_euler',lambda t:(R(90-3+wob(t)+(1-fall(t))*-520),R((1-fall(t))*40),R((1-fall(t))*-200)))
    for c,s_ in (('發',-1),('萬',1)):
        o=tile(c,(0,.5,-3),(90,0,0),.92)
        curve(o,'location',lambda t,s_=s_:(s_*1.74*back((t-HIT-.10)/.5),.42,(H*.92/2) if t>HIT+.05 else -4))
        curve(o,'rotation_euler',lambda t,s_=s_:(R(87),0,R(s_*11*back((t-HIT-.10)/.5))))
    # 立体金字，一个个落下来
    TF=bpy.data.fonts.load(os.path.join(os.path.dirname(os.path.abspath(__file__)),'title.ttf'))
    gold=mat('goldT',(1,.60,.17),.20,.4,1); face=mat('faceT',(1,.86,.55),.25,.7,0,0,.30)
    for k,ch in enumerate('上桌麻将'):
        root=bpy.data.objects.new('L',None); sc.collection.objects.link(root)
        for ex,bv,mm,zz,off in ((.13,.05,gold,0,0),(.012,.006,face,.176,0)):
            c=bpy.data.curves.new('c','FONT'); c.body=ch; c.font=TF; c.size=1.62; c.extrude=ex; c.bevel_depth=bv; c.bevel_resolution=4; c.offset=off; c.resolution_u=1 if ch=='麻' else 12; c.align_x='CENTER'; c.materials.append(mm)
            o=bpy.data.objects.new('c',c); sc.collection.objects.link(o); bpy.context.view_layer.update(); b=[Vector(v) for v in o.bound_box]; o.parent=root
            if zz==0: ox=-(min(v.x for v in b)+max(v.x for v in b))/2; oy=-min(v.y for v in b)
            o.location=(ox,oy,zz)
        t0=HIT+.42+.13*k; x=(k-1.5)*1.66
        def z(t,t0=t0): u=(t-t0)/.24; return 9 if u<0 else 4.2*(1-u*u) if u<1 else (.28*4*((u-1)/.75)*(1-(u-1)/.75) if u<1.75 else 0)
        curve(root,'location',lambda t,x=x,z=z:(x,-2.55,z(t)+.02))
        curve(root,'rotation_euler',lambda t,t0=t0,k=k:(R(78-26*(1-out3((t-t0)/.3))),0,R((-1)**k*9*(1-out3((t-t0)/.42)))))
    # 拍下去：一圈光、金星
    ge=mat('gold',(1,.62,.18),.3,emit=9)
    bpy.ops.mesh.primitive_torus_add(major_radius=1,minor_radius=.012,major_segments=128,minor_segments=8,location=(0,0,.03)); ring_=bpy.context.object; rm=mat('ring',(1,.70,.28),.4,emit=1); ring_.data.materials.append(rm); es=rm.node_tree.nodes['Principled BSDF'].inputs['Emission Strength']
    for f in range(1,END+1):
        u=(f/FPS-HIT)/.75; r_=max(.001,.4+7.5*out3(u)) if u>0 else .001; ring_.scale=(r_,r_,1); ring_.keyframe_insert('scale',frame=f); es.default_value=12*(1-u)**2 if 0<u<1 else 0; es.keyframe_insert('default_value',frame=f)
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=2,radius=1); seed=bpy.context.object; seed.data.materials.append(ge); seed.hide_render=True
    for n in range(230):
        o=seed.copy(); o.hide_render=False; sc.collection.objects.link(o); an=random.uniform(0,2*math.pi); v=random.uniform(1.5,7.5); vz=random.uniform(2.5,8.5); big=random.choice([.010,.014,.018,.026]); life=random.uniform(.6,1.5)
        for f in range(int(HIT*FPS)-1,END+1,2):
            u=max(0,f/FPS-HIT); e=(1-math.exp(-2.2*u))/2.2; zz=max(.02,.15+vz*e-3.4*u*u); q=big*max(0,1-u/life)*(u>0); o.location=(math.cos(an)*v*e,math.sin(an)*v*e,zz); o.scale=(q,q,q); o.keyframe_insert('location',frame=f); o.keyframe_insert('scale',frame=f)
        o.scale=(0,0,0); o.keyframe_insert('scale',frame=1)
    for n in range(70):          # 一直飘着的浮尘
        o=seed.copy(); o.hide_render=False; sc.collection.objects.link(o); p=(random.uniform(-6,6),random.uniform(-5,3),random.uniform(.2,4)); q=random.choice([.006,.008,.011]); near=p[1]<-1.2
        for f,k_ in ((1,0 if near else 1),(132,0 if near else 1),(149,1)): o.scale=(q*k_,)*3; o.keyframe_insert('scale',frame=f)
        d=[random.uniform(-.25,.25) for _ in range(3)]
        for f in (1,END): o.location=tuple(p[i]+d[i]*f/FPS for i in range(3)); o.keyframe_insert('location',frame=f)
    # 牌墙后面：棋牌室的暖光虚景。只给镜头看，不参与照明
    bpy.ops.mesh.primitive_plane_add(size=1,location=(0,19,6),rotation=(R(90),0,0)); bd=bpy.context.object; bd.scale=(70,26,1); bm=bpy.data.materials.new('bd'); bm.use_nodes=True; nt=bm.node_tree; nt.nodes.clear(); N=nt.nodes.new
    tc=N('ShaderNodeTexCoord'); sx=N('ShaderNodeSeparateXYZ'); rp=N('ShaderNodeValToRGB'); em=N('ShaderNodeEmission'); ou=N('ShaderNodeOutputMaterial'); e=rp.color_ramp.elements; e[0].position=.22; e[0].color=(.060,.026,.010,1); e[1].position=.80; e[1].color=(.006,.014,.012,1); m2=e.new(.42); m2.color=(.030,.022,.014,1)
    for a,b in ((tc.outputs['UV'],sx.inputs[0]),(sx.outputs['Y'],rp.inputs[0]),(rp.outputs[0],em.inputs[0]),(em.outputs[0],ou.inputs[0])): nt.links.new(a,b)
    bd.data.materials.append(bm); back_=[bd]; rb=random.Random(3)
    lampm=[mat('bk%d'%n,c,.5,emit=v) for n,(c,v) in enumerate((((.9,.36,.09),.85),((.9,.50,.20),.7),((.8,.13,.05),.8),((.12,.50,.32),.45)))]
    for n in range(58):
        bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=2,radius=rb.uniform(.28,.62),location=(rb.uniform(-17,17),rb.uniform(12,17.5),rb.uniform(1.3,6.2))); q_=bpy.context.object; q_.data.materials.append(lampm[rb.choice([0,0,0,1,1,2,3])]); back_.append(q_)
    for q_ in back_: q_.visible_diffuse=q_.visible_glossy=q_.visible_shadow=False
    flash=lambda t: math.exp(-7*(t-HIT)) if t>=HIT else 0
    lamp((-3.5,-5,7),(0,-.6,.6),3.5,(1,.95,.86),lambda t:150*io((t-.1)/.8)+210*io((t-HIT+.1)/.5)+600*flash(t)+120*io(t/.8)*(1-io((t-1.9)/.5)))
    lamp((0,7,4.2),(0,0,.6),5,(1,.64,.26),lambda t:95*io(t/.6)+705*io((t-2.05)/.4))          # 开头镜头低，牌墙上沿正对着这盏灯，压暗才不会死白
    lamp((6,-2,3),(0,-1,.6),3,(.55,.92,.8),lambda t:90*io(t/.8)+40*io((t-HIT)/.8))
    sw=lamp((-7,-6,2),(0,-2,.6),.9,(1,.93,.80),lambda t:260*math.sin(math.pi*max(0,min(1,(t-3.0)/.85)))+60*math.sin(math.pi*max(0,min(1,t/1.25))))
    curve(sw,'location',lambda t:(-7+14*io((t-3.0)/.85),-6,2.2) if t>2 else (-7+9*io(t/1.25),-3.2,1.9))
    sp=bpy.data.lights.new('s','SPOT'); so=bpy.data.objects.new('s',sp); sp.spot_size=R(46); sp.spot_blend=1; sp.shadow_soft_size=.6; sp.color=(1,.93,.80); so.location=(0,-3.2,11); so.rotation_euler=(Vector((0,-.9,0))-Vector((0,-3.2,11))).to_track_quat('-Z','Y').to_euler(); sc.collection.objects.link(so)
    for f in range(1,END+1): sp.energy=2300*io((f/FPS-HIT+.35)/.6); sp.keyframe_insert('energy',frame=f)
    cam((0,0,10),(0,0,0),41); C=sc.camera; C.data.dof.use_dof=True; C.data.dof.aperture_fstop=.55
    keys=[(0,(-8.2,-4.6,3.0),(-5.2,-.4,.7)),(1.30,(-2.2,-6.2,2.6),(-.6,0,1.5)),(1.92,(-.6,-6.4,2.2),(0,0,1.2)),(3.05,(0,-10.9,5.6),(0,-1.05,.52)),(4.2,(0,-10.6,5.45),(0,-1.05,.52))]
    def path(t,i):
        for (t0,*a),(t1,*b) in zip(keys,keys[1:]):
            if t<=t1: u=(t-t0)/(t1-t0); u=io(u) if t1>1.95 else (u if t0==0 else u*(2-u)*.5+u*.5); return Vector(a[i]).lerp(Vector(b[i]),u)
        return Vector(keys[-1][1+i])
    for f in range(1,END+1):
        t=f/FPS; p,q=path(t,0),path(t,1); s_=.10*flash(t); p=p+Vector((s_*math.sin(t*95),0,s_*math.cos(t*83)))
        C.location=p; C.rotation_mode='QUATERNION'; C.rotation_quaternion=(q-p).to_track_quat('-Z','Y'); C.keyframe_insert('location',frame=f); C.keyframe_insert('rotation_quaternion',frame=f)
        C.data.dof.focus_distance=(q-p).length; C.data.dof.keyframe_insert('focus_distance',frame=f)
    if os.environ.get('EV'):
        sc.render.engine='BLENDER_EEVEE_NEXT' if 'BLENDER_EEVEE_NEXT' in [e.identifier for e in bpy.types.RenderSettings.bl_rna.properties['engine'].enum_items] else 'BLENDER_EEVEE'
        ev=sc.eevee; ev.taa_render_samples=smp; ev.use_raytracing=True; ev.ray_tracing_options.resolution_scale='1'; ev.use_shadows=True; ev.shadow_ray_count=2; ev.shadow_step_count=6; ev.use_fast_gi=True
        for x in ('motion_blur_steps',): 
            if hasattr(ev,x): setattr(ev,x,4)
    lo,hi,*st=[int(x) for x in kind[1:].split('-')]
    for f in range(lo,hi+1,st[0] if st else 1):
        fn=f'{out}{f:04d}.png'
        if os.path.exists(fn): continue
        sc.frame_set(f); sc.render.filepath=fn; bpy.ops.render.render(write_still=True)
    raise SystemExit(0)
if kind.startswith('O'):      # 开场：O起始帧-结束帧[-步长]
    import random
    random.seed(7); FPS=60; END=162
    sc.render.resolution_x=res; sc.render.resolution_y=int(res*.46)//2*2; sc.render.fps=FPS; sc.frame_start=1; sc.frame_end=END
    sc.render.use_motion_blur=True; sc.render.motion_blur_shutter=.45
    world((0,0,0),0)
    def key(o,p,f,v,ease='BEZIER'):
        setattr(o,p,v); o.keyframe_insert(p,frame=f)
    def curve(o,p,pts,fn):          # 逐帧算好缓动，曲线自己说了算
        for f in range(1,END+1): setattr(o,p,fn(f/FPS)); o.keyframe_insert(p,frame=f)
    def out5(t): t=max(0,min(1,t)); return 1-(1-t)**5
    def back(t): t=max(0,min(1,t)); c=1.15; return 1+(c+1)*(t-1)**3+c*(t-1)**2
    def io(t): t=max(0,min(1,t)); return t*t*(3-2*t)
    R=math.radians
    a=tile('中',(0,0,0),(0,0,0),1); b=tile('發',(0,0,-1),(0,0,0),.92); c=tile('萬',(0,0,-1),(0,0,0),.92)
    def drift(t): return .05*math.sin(t*1.3)
    curve(a,'location',0,lambda t:(0,.62+(1-out5((t-.15)/1.25))*-.5+drift(t)*.4,.55-(1-out5((t-.15)/1.25))*7))
    curve(a,'rotation_euler',0,lambda t:(R(-5+(1-out5((t-.15)/1.35))*-50),R((1-out5((t-.15)/1.45))*-430+4*math.sin(t*.9)),R((1-out5((t-.15)/1.35))*26)))
    for o,s_ in ((b,-1),(c,1)):
        curve(o,'location',0,lambda t,s_=s_:(s_*1.55*back((t-1.02)/.62),.62+.04*back((t-1.02)/.62)+drift(t-.2)*.4,-1.0-(1-io((t-.85)/.3))*8))
        curve(o,'rotation_euler',0,lambda t,s_=s_:(R(-5),R(-s_*18*back((t-1.02)/.62)),R(-s_*8*back((t-1.02)/.62))))
    L=[]
    def key_area(loc,at,size,col): area(loc,at,size,0,col); L.append(bpy.context.scene.objects[-1]); return L[-1]
    def lamp(o,fn):
        for f in range(1,END+1): o.data.energy=fn(f/FPS); o.data.keyframe_insert('energy',frame=f)
    k=key_area((-4,4.5,6),(0,.6,0),3,(1,.96,.9)); lamp(k,lambda t:470*io((t-.7)/.6))
    r1=key_area((0,6,-3.2),(0,.6,0),4,(1,.62,.22)); lamp(r1,lambda t:1000*io(t/.5))
    r2=key_area((5,-1,3),(0,.6,0),2.5,(.55,.9,.8)); lamp(r2,lambda t:120*io((t-.5)/.6))
    sw=key_area((-7,1,3.2),(0,.6,0),.7,(1,.93,.8)); lamp(sw,lambda t:95*math.sin(math.pi*max(0,min(1,(t-1.35)/.75)))+200*math.sin(math.pi*max(0,min(1,t/.8))))
    curve(sw,'location',0,lambda t:(-7+14*io((t-1.35)/.75) if t>1 else -5+10*io(t/.8),1.2,3.4))
    g=mat('gold',(1,.62,.18),.3,emit=9)
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=2,radius=1); seed=bpy.context.object; seed.data.materials.append(g); seed.hide_render=True
    for n in range(190):
        o=seed.copy(); o.hide_render=False; sc.collection.objects.link(o); an=random.uniform(0,2*math.pi); sp=random.uniform(1.6,6.2); up=random.uniform(-.5,1.1); z=random.uniform(-2.5,3); big=random.choice([.008,.011,.014,.02]); life=random.uniform(.7,1.65); t0=1.04+random.uniform(0,.06)
        for f in range(int(t0*FPS)-1,END+1,2):
            t=f/FPS-t0; u=max(0,t); e=1-math.exp(-3.2*u); o.location=(math.cos(an)*sp*e,.62+math.sin(an)*sp*.55*e+up*.35*u-.28*u*u,-.6+z*e); q=big*max(0,1-u/life)*(1 if t>0 else 0); o.scale=(q,q,q); o.keyframe_insert('location',frame=f); o.keyframe_insert('scale',frame=f)
        o.scale=(0,0,0); o.keyframe_insert('scale',frame=1)
    cam((0,0,11),(0,0,0),45)
    bpy.ops.mesh.primitive_plane_add(size=26,location=(0,.5,-5)); w=bpy.data.materials.new('glow'); w.use_nodes=True; nt=w.node_tree; nt.nodes.clear(); N=nt.nodes.new; tc=N('ShaderNodeTexCoord'); mp=N('ShaderNodeMapping'); mp.inputs['Location'].default_value=(-.5,-.5,0); mp.inputs['Scale'].default_value=(1,1,1); ln=N('ShaderNodeVectorMath'); ln.operation='LENGTH'; rp=N('ShaderNodeValToRGB'); rp.color_ramp.interpolation='B_SPLINE'; rp.color_ramp.elements[0].color=(.006,.085,.06,1); rp.color_ramp.elements[1].color=(0,0,0,1); rp.color_ramp.elements[1].position=.21; em=N('ShaderNodeEmission'); ou=N('ShaderNodeOutputMaterial'); nt.links.new(tc.outputs['UV'],mp.inputs['Vector']); nt.links.new(mp.outputs[0],ln.inputs[0]); nt.links.new(ln.outputs['Value'],rp.inputs[0]); nt.links.new(rp.outputs[0],em.inputs[0]); nt.links.new(em.outputs[0],ou.inputs[0]); bpy.context.object.data.materials.append(w)
    for q in range(1,END+1): em.inputs[1].default_value=io((q/FPS-.75)/.9); em.inputs[1].keyframe_insert('default_value',frame=q)
    sc.camera.data.dof.use_dof=True; sc.camera.data.dof.focus_distance=9.9; sc.camera.data.dof.aperture_fstop=.32
    curve(sc.camera,'location',0,lambda t:(0,0,11.6-.6*out5(t/2.6)))
    lo,hi,*st=[int(x) for x in kind[1:].split('-')]
    for f in range(lo,hi+1,st[0] if st else 1):
        fn=f'{out}{f:04d}.png'
        if os.path.exists(fn): continue
        sc.frame_set(f); sc.render.filepath=fn; bpy.ops.render.render(write_still=True)
else:
    sc.render.filepath=out; bpy.ops.render.render(write_still=True)
