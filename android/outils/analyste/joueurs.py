import json,numpy as np,cv2
ref={}
for l in open('vision.jsonl'):
    if l.startswith('{'): r=json.loads(l); ref[r['image']]=r
def feet(src,vis):
    out={}
    for n,r in ref.items():
        id,i,part=n[:-4].split('-'); w=r['cadre']
        H=cv2.getPerspectiveTransform(np.float32(r['coins']),np.float32([[0,0],[6.1,0],[6.1,13.4],[0,13.4]]))
        for body in src[n]:
            a=[p for p in body if p[2]>=vis]
            if not a: continue
            x=w[0]+np.mean([p[0] for p in a])*w[2]; y=w[1]+np.mean([p[1] for p in a])*w[3]
            X,Y=cv2.perspectiveTransform(np.float32([[[x,y]]]),H)[0,0]
            if -1<X<7.1 and -1.2<Y<14.6:
                side='loin' if Y<6.7 else 'pres'
                out.setdefault((id,i,side),[]).append((float(X),float(Y),part))
    return out
base=feet({n:r['chevilles'] for n,r in ref.items()},.3); N=len(ref)//2
print('images',N,'| Apple Vision : près',sum(k[2]=='pres' for k in base),'loin',sum(k[2]=='loin' for k in base))
ids=sorted({n[:5] for n in ref})
for k in('lite','full','heavy'):
    f=feet({(j:=json.loads(l))['image']:j['chevilles'] for l in open(k+'.jsonl')},.3)
    for s in('pres','loin'):
        A={q for q in base if q[2]==s}; B={q for q in f if q[2]==s}
        d=[min(np.hypot(a[0]-b[0],a[1]-b[1]) for a in base[q] for b in f[q]) for q in A&B]
        print(k,s,f'trouvé {len(B)}/{N}; des {len(A)} de Vision : {len(A&B)}; écart médian {np.median(d):.2f} m, p90 {np.percentile(d,90):.2f} m; multiples {sum(len({p for *_,p in f[q]})<len(f[q]) for q in B)}', 'par vidéo',[sum(q[0]==i for q in B) for i in ids])
for s in('pres','loin'): print('vision',s,[sum(q[0]==i and q[2]==s for q in base) for i in ids])
print('--- zones agrandies')
import os
T=json.load(open('tuiles.json')); 
for k in('lite','full','heavy'):
    out={}
    for l in open(f'tuiles_{k}.jsonl'):
        j=json.loads(l); r=T[j['image']]; id,i,_=j['image'][:-4].split('-'); w=r['cadre']
        H=cv2.getPerspectiveTransform(np.float32(r['coins']),np.float32([[0,0],[6.1,0],[6.1,13.4],[0,13.4]]))
        for body in j['chevilles']:
            a=[p for p in body if p[2]>=.3 and 0<p[0]<1 and 0<p[1]<1]
            if not a: continue
            X,Y=cv2.perspectiveTransform(np.float32([[[w[0]+np.mean([p[0] for p in a])*w[2],w[1]+np.mean([p[1] for p in a])*w[3]]]]),H)[0,0]
            if -1<X<7.1 and -1.2<Y<14.6: out.setdefault((id,i,'loin' if Y<6.7 else 'pres'),[]).append((float(X),float(Y)))
    for s in('pres','loin'):
        A={q for q in base if q[2]==s}; B={q for q in out if q[2]==s}
        near=[min(np.hypot(a[0]-b[0],a[1]-b[1]) for a in base[q] for b in out[q]) for q in A&B]
        faux=[sum(min(np.hypot(a[0]-b[0],a[1]-b[1]) for a in base[q])>1 for b in out[q])>0 for q in A&B]
        print(k,s,f'trouvé {len(B)}/{N}; des {len(A)} de Vision : {len(A&B)}, à moins de 1 m {sum(d<1 for d in near)}; écart médian {np.median(near):.2f} m; images avec une position à plus de 1 m {sum(faux)}','par vidéo',[sum(q[0]==i for q in B) for i in ids])
