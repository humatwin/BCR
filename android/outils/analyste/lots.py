import cv2,numpy as np
from ai_edge_litert.interpreter import Interpreter
c=cv2.VideoCapture('validation/00004.mp4'); f=[]
while True:
    ok,im=c.read()
    if not ok: break
    f.append(cv2.resize(im,(512,288),interpolation=cv2.INTER_AREA)[:,:,::-1])
x=np.array(f); bg=np.median(x[((np.arange(9)+.5)/9*len(x)).astype(int)],0).astype(np.uint8)
it=Interpreter('tracknet_f32.tflite',num_threads=4); it.allocate_tensors()
for n in range(5):
    a=np.concatenate([bg[None],x[n*40:n*40+8]]).transpose(1,2,0,3).reshape(288,512,27).astype(np.uint8); a.tofile(f'bench/lot{n}.bin')
    it.set_tensor(it.get_input_details()[0]['index'],a[None].astype('float32')/255); it.invoke(); y=it.get_tensor(it.get_output_details()[0]['index'])[0]
    print(f'lot{n}.bin pics',' '.join(f'{h.argmax()}:{h.max():.4f}' for h in y))
