import bpy,sys,numpy as np
from mathutils import Vector,kdtree
from mathutils.bvhtree import BVHTree
f,out=sys.argv[-2:]; LO='lolipop' in f
L=dict(yaw=-33,cz=.955,eyes=[(215,620),(360,605),(565,550),(750,515)]) if LO else dict(yaw=-6,cz=.975,eyes=[(330,515),(535,565),(745,560),(945,525)])
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=f)
o=[x for x in bpy.data.objects if x.type=='MESH'][0]; bpy.context.view_layer.objects.active=o; o.select_set(True); bpy.ops.object.transform_apply(location=True,rotation=True,scale=True)
me=o.data; co=np.empty(len(me.vertices)*3,np.float32); me.vertices.foreach_get('co',co); co=co.reshape(-1,3).astype(float)
F=np.empty(len(me.loops),np.int32); me.loops.foreach_get('vertex_index',F); F=F.reshape(-1,3); uv=np.empty(len(me.loops)*2,np.float32); me.uv_layers[0].data.foreach_get('uv',uv); uv=uv.reshape(-1,3,2)
tree=BVHTree.FromPolygons([Vector(c) for c in co],[tuple(map(int,t)) for t in F])
r=np.radians(L['yaw']); d=np.array([np.sin(r),-np.cos(r),0]); rt=np.array([np.cos(r),np.sin(r),0]); m=np.array([0,.02,L['cz']])
def pick(x,y):
    p=m+rt*(x-500)*.0002+np.array([0,0,1])*(500-y)*.0002; h=tree.ray_cast(Vector(p+d),Vector(-d)); return np.array(h[0])
E=np.array([pick(*p) for p in L['eyes']]); print('INFO eyes3d',E.round(4).tolist())
n=(E[2]-E[1]); n/=np.linalg.norm(n); c=(E[1]+E[2])/2
# 对称面 ICP：眼周/额头/鼻子
im=next(i for i in bpy.data.images if i.name.endswith('0901')); a=np.empty(im.size[0]*im.size[1]*4,np.float32); im.pixels.foreach_get(a); a=a.reshape(im.size[1],im.size[0],4)[...,:3]
fu=uv.mean(1); fc=a[np.clip((fu[:,1]*4096).astype(int),0,4095),np.clip((fu[:,0]*4096).astype(int),0,4095)]; ctr=co[F].mean(1)
skin=(fc[:,0]>.6)&(fc[:,0]-fc[:,1]<.22)&(fc[:,0]-fc[:,1]>.02)&(fc[:,0]>fc[:,2])
up=np.array([0,0,1.]); 
for it in range(60):
    x=n; z=up-up@x*x; z/=np.linalg.norm(z); y=np.cross(z,x); q=(ctr-c)@np.stack([x,y,z],1)
    if it%10==0: S=np.where(skin&(abs(q[:,0])<.05)&(q[:,1]<.03)&(q[:,1]>-.05)&(q[:,2]>-.033)&(q[:,2]<.05))[0][::25]
    P=ctr[S]; R=P-2*((P-c)@n)[:,None]*n; N=[tree.find_nearest(Vector(p)) for p in R]; Q=np.array([h[0] for h in N]); dist=np.array([h[3] for h in N]); ok=dist<np.quantile(dist,.75)
    # 由点对 P<->Q 拟合平面：法线 ~ 差向量, 中点在面上 (point-to-plane 高斯牛顿)
    nn=np.array([h[1] for h in N]); res=((R-Q)*nn).sum(1)
    T=[np.cross(n,[0,0,1.]),None]; T[0]/=np.linalg.norm(T[0]); T[1]=np.cross(n,T[0])
    # dR/dc_n = 2 n ; dR/dn(t) = -2(((P-c)·t) n + ((P-c)·n) t)
    J=np.stack([2*(nn@n)]+[-2*(((P-c)@t)*(nn@n)+((P-c)@n)*(nn@t)) for t in T],1); s=np.linalg.lstsq(J[ok],-res[ok],rcond=None)[0]
    c=c+n*s[0]; n=n+T[0]*s[1]+T[1]*s[2]; n/=np.linalg.norm(n)
print('INFO icp n',n.round(4),'rms mm',(1000*np.sqrt((res[ok]**2).mean())).round(3),'n pts',len(S),'step',s)
x=n; z=up-up@x*x; z/=np.linalg.norm(z); y=np.cross(z,x); M=np.stack([x,y,z],1); e0=(E[1]+E[2])/2; e0=e0-((e0-c)@n)*n
q=(co-e0)@M; print('INFO eyes local',((E-e0)@M).round(4).tolist())
keep=(q[F][:,:,2].mean(1)>-.24)&(abs(q[F][:,:,0].mean(1))<.25); F=F[keep]; uv=uv[keep]; fc=fc[keep]; u,inv=np.unique(F,return_inverse=True); q=q[u]; F=inv.reshape(-1,3)
np.savez(out+'.npz',co=q,F=F,uv=uv,fc=fc,eyes=(E-e0)@M); print('INFO faces',len(F))
bpy.data.objects.remove(o); me=bpy.data.meshes.new('h'); me.from_pydata(q.tolist(),[],F.tolist()); l=me.uv_layers.new(); l.data.foreach_set('uv',uv.ravel()); h=bpy.data.objects.new('h',me); sc=bpy.context.scene; sc.collection.objects.link(h)
mt=bpy.data.materials.new('m'); mt.use_nodes=True; nt=mt.node_tree; t=nt.nodes.new('ShaderNodeTexImage'); t.image=im; e=nt.nodes.new('ShaderNodeEmission'); nt.links.new(t.outputs[0],e.inputs[0]); nt.links.new(e.outputs[0],next(n for n in nt.nodes if n.type=='OUTPUT_MATERIAL').inputs[0]); me.materials.append(mt)
sc.render.engine='CYCLES'; sc.cycles.samples=4; sc.view_settings.view_transform='Standard'; w=bpy.data.worlds.new('w'); sc.world=w
cm=bpy.data.cameras.new('c'); k=bpy.data.objects.new('c',cm); sc.collection.objects.link(k); sc.camera=k; cm.type='ORTHO'; cm.ortho_scale=.35; sc.render.resolution_x=sc.render.resolution_y=700
for i,(dd) in enumerate([(0,-1,0),(-1,0,0),(1,0,0)]):
    dd=Vector(dd); t=Vector((0,.05 if i else 0,-.05)); k.location=t+dd*3; k.rotation_euler=(-dd).to_track_quat('-Z','Y').to_euler(); sc.render.filepath=f'{out}{i}.png'; bpy.ops.render.render(write_still=True)
