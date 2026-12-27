"""Même traitement que ShuttleDetector.swift, avec le modèle LiteRT. Usage : run_tflite.py modele sortie ids…"""
import sys, json, time, cv2, numpy as np
from ai_edge_litert.interpreter import Interpreter
it=Interpreter(sys.argv[1],num_threads=4); it.allocate_tensors()
I,O=it.get_input_details()[0]['index'],it.get_output_details()[0]['index']
with open(sys.argv[2],'w') as out:
    for id in sys.argv[3:]:
        c=cv2.VideoCapture(f'validation/{id}.mp4'); f=[]
        while True:
            ok,im=c.read()
            if not ok: break
            f.append(cv2.resize(im,(512,288),interpolation=cv2.INTER_AREA)[:,:,::-1])
        x=np.array(f); N=len(x)
        bg=np.median(x[((np.arange(9)+.5)/9*N).astype(int)],0).astype(np.uint8)
        dots=[]; spent=0; runs=0
        for i in range(0,N,8):
            k=np.minimum(np.arange(i,i+8),N-1)
            a=np.concatenate([bg[None],x[k]]).transpose(1,2,0,3).reshape(1,288,512,27).astype('float32')/255
            t=time.time(); it.set_tensor(I,a); it.invoke(); y=it.get_tensor(O)[0]; spent+=time.time()-t; runs+=1
            for j,h in enumerate(y[:N-i]):
                q=h.max()
                if q<.4: continue
                v,u=np.unravel_index(h.argmax(),h.shape); y0,x0=max(0,v-5),max(0,u-5)
                w=h[y0:v+6,x0:u+6]; p,r=np.where(w>max(.35,.55*q))
                dots.append([i+j,(x0+r.mean()+.5)/512,(y0+p.mean()+.5)/288,float(q)])
        out.write(json.dumps(dict(id=id,frames=N,ms=1000*spent/runs,dots=dots))+'\n'); out.flush()
        print(id,N,round(1000*spent/runs),'ms par passage',flush=True)
