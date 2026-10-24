from pathlib import Path
import argparse,json,cv2,numpy as np
p=argparse.ArgumentParser();p.add_argument('--source',required=True);p.add_argument('--target',required=True);p.add_argument('--start',type=int,default=0);p.add_argument('--count',type=int,default=600);p.add_argument('--output',required=True);args=p.parse_args()
output_path=Path(args.output);out=output_path.parent;out.mkdir(parents=True,exist_ok=True)
srcp=Path(args.source);tgtp=Path(args.target)
mapping=json.loads(Path(__file__).with_name('matte-frame-map.json').read_text(encoding='utf-8-sig'))['target_to_source_frame']
A=np.array([[.5640962435737109,.0004541391850181753,803.5237108273584],[-.0004541391850181753,.5640962435737109,114.48964047645123]],np.float32)
key=np.array([107.,164.,137.],np.float32); W,H=1280,720
# Cache decoded source frames; their frame numbers come from motion-sensitive per-frame patch matching.
s= cv2.VideoCapture(str(srcp)); source=[]
while True:
 ok,f=s.read()
 if not ok:break
 source.append(f)
s.release(); assert len(source)==241
T=cv2.VideoCapture(str(tgtp)); T.set(cv2.CAP_PROP_POS_FRAMES,args.start)
writer=cv2.VideoWriter(str(output_path),cv2.CAP_MSMF,cv2.VideoWriter_fourcc(*'H264'),30,(W,H)); assert writer.isOpened()
metrics=[]
for local in range(args.count):
 ti=args.start+local; ok,bg=T.read(); assert ok,(ti,'target decode')
 si=int(mapping[ti]); src=source[si]
 hsv=cv2.cvtColor(src,cv2.COLOR_BGR2HSV); B,G,R=cv2.split(src)
 bgHue=(hsv[:,:,0]>=36)&(hsv[:,:,0]<=53)&(hsv[:,:,1]>=20)
 greenDom=(G.astype(np.int16)>R.astype(np.int16)+4)&(G.astype(np.int16)>B.astype(np.int16)+6)&(G>95)
 coreSrc=(~(bgHue|greenDom)).astype(np.uint8); coreSrc[890:,545:]=0
 di=cv2.distanceTransform(coreSrc,cv2.DIST_L2,3); do=cv2.distanceTransform(1-coreSrc,cv2.DIST_L2,3)
 alpha=np.clip((di-do+1.8)/3.6,0,1).astype(np.float32); alpha[890:,545:]=0
 f=src.astype(np.float32); edge=(alpha>0.02)&(alpha<0.995)
 unmix=(f-(1-alpha[:,:,None])*key[None,None,:])/np.maximum(alpha[:,:,None],0.15); f[edge]=np.clip(unmix[edge],0,255)
 pa=cv2.warpAffine(alpha,A,(W,H),flags=cv2.INTER_LINEAR,borderMode=cv2.BORDER_CONSTANT,borderValue=0)
 pf=cv2.warpAffine(f*alpha[:,:,None],A,(W,H),flags=cv2.INTER_LINEAR,borderMode=cv2.BORDER_CONSTANT,borderValue=0)
 pa=np.clip(pa,0,1); fg=np.divide(pf,pa[:,:,None],out=np.zeros_like(pf),where=pa[:,:,None]>0.01)
 sil=(pa>0.5).astype(np.uint8)
 core=cv2.erode((pa>0.97).astype(np.uint8),np.ones((3,3),np.uint8),iterations=1)
 outer=cv2.dilate(sil,np.ones((5,5),np.uint8),iterations=1)
 ring=(outer>0)&(core==0)
 clean=cv2.inpaint(bg,outer.astype(np.uint8)*255,3,cv2.INPAINT_TELEA).astype(np.float32)
 # Replace green excess only on the source matte edge. Blue/cyan with B>=G remains untouched.
 fg[:,:,1]=np.minimum(fg[:,:,1],np.maximum(fg[:,:,0],fg[:,:,2])+2)
 blend=clean*(1-pa[:,:,None])+fg*pa[:,:,None]
 result=bg.copy(); result[ring]=np.clip(np.rint(blend[ring]),0,255).astype(np.uint8)
 result[core>0]=bg[core>0]; result[~ring]=bg[~ring]
 writer.write(result)
 if local%100==0: print(f'render {local}/{args.count}',flush=True)
 if local in (0,args.count//2,args.count-1): cv2.imwrite(str(out/f'{Path(args.output).stem}-frame-{ti:03d}.png'),result)
 metrics.append({'target_frame':ti,'source_frame':si,'core_px':int(core.sum()),'ring_px':int(ring.sum()),'core_identity':int(np.abs(result[core>0].astype(np.int16)-bg[core>0].astype(np.int16)).max()) if core.any() else 0,'outside_identity':int(np.abs(result[~ring].astype(np.int16)-bg[~ring].astype(np.int16)).max())})
writer.release();T.release()
(out/(Path(args.output).stem+'-metrics.json')).write_text(json.dumps(metrics,indent=2),encoding='utf-8')
print('wrote',args.output,'frames',args.count,'bytes',output_path.stat().st_size)
