"""Versions allégées : résolution réduite, sur cinq vidéos. Même réseau, mêmes poids."""
import sys,json,time,cv2,torch,numpy as np
from model import TrackNet
m=TrackNet(27,8); m.load_state_dict(torch.load('TrackNet.pt',weights_only=True,map_location='cpu')['model']); m.eval().to('mps')
for W,H in((512,288),(384,216),(256,144)):
    out=open(f'light_{W}.jsonl','w'); T=0
    for id in ['00001','00003','00004','00005','00006','00007','00009','00011','00012']:
        c=cv2.VideoCapture(f'validation/{id}.mp4'); f=[]
        while True:
            ok,im=c.read()
            if not ok: break
            f.append(cv2.resize(im,(W,H),interpolation=cv2.INTER_AREA)[:,:,::-1])
        x=np.array(f); N=len(x); bg=np.median(x[((np.arange(9)+.5)/9*N).astype(int)],0).astype(np.uint8); dots=[]; R=5*W/512
        for i in range(0,N,8):
            k=np.minimum(np.arange(i,i+8),N-1); a=np.concatenate([bg[None],x[k]]).transpose(0,3,1,2).reshape(1,27,H,W).astype('float32')/255
            with torch.no_grad(): y=m(torch.from_numpy(a).to('mps')).cpu().numpy()[0]
            for j,h in enumerate(y[:N-i]):
                q=h.max()
                if q<.4: continue
                v,u=np.unravel_index(h.argmax(),h.shape); y0,x0=max(0,v-5),max(0,u-5); w=h[y0:v+6,x0:u+6]; p,r=np.where(w>max(.35,.55*q))
                dots.append([i+j,(x0+r.mean()+.5)/W,(y0+p.mean()+.5)/H,float(q)])
        out.write(json.dumps(dict(id=id,dots=dots))+'\n')
    out.close()
