import json,cv2,numpy as np
idx={}
for l in open('vision.jsonl'):
    if not l.startswith('{'): continue
    r=json.loads(l)
    if not r['image'].endswith('tout.jpg'): continue
    im=cv2.imread('bench/images/'+r['image']); h,w=im.shape[:2]; c=np.array(r['coins'])*[w,h]
    H=cv2.getPerspectiveTransform(np.float32([[0,0],[6.1,0],[6.1,13.4],[0,13.4]]),np.float32(c)); n=0
    for y0,y1,rows in((0,6.7,2),(6.7,13.4,2)):
        for k in range(rows):
            # Pieds visés au sol ; fenêtre carrée d’environ 3,4 m de côté à cette profondeur.
            Y=y0+(y1-y0)*(k+.6)/rows
            a,b=cv2.perspectiveTransform(np.float32([[[0,Y],[6.1,Y]]]),H)[0]; m=(b[0]-a[0])/6.1; S=int(3.4*m)
            for X in(1.0,3.05,5.1):
                x=a[0]+X*m-S/2; y=a[1]-S*.72
                q=[int(max(0,x)),int(max(0,y)),int(min(w,x+S)),int(min(h,y+S))]
                if q[2]-q[0]<40 or q[3]-q[1]<40: continue
                name=f"{r['image'][:-9]}-t{n:02d}.jpg"; n+=1
                cv2.imwrite('bench/tuiles/'+name,im[q[1]:q[3],q[0]:q[2]],[1,95]); idx[name]=dict(cadre=[q[0]/w,q[1]/h,(q[2]-q[0])/w,(q[3]-q[1])/h],coins=r['coins'])
json.dump(idx,open('tuiles.json','w')); print(len(idx))
