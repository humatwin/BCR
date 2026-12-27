"""TrackNetV3 (PyTorch) vers LiteRT. Poids vérifiés par empreinte, lus sans exécuter de code."""
import hashlib, sys, torch, numpy as np
sys.path.insert(0, '.')
from model import TrackNet
import litert_torch
assert hashlib.sha256(open('TrackNet.pt','rb').read()).hexdigest()=='df867641a02712b021f04548ff4b1208ddfdb47f629ab2094ceb978667e83b1a'
c=torch.load('TrackNet.pt',weights_only=True,map_location='cpu')
m=TrackNet(27,8); m.load_state_dict(c['model']); m.eval()
x=torch.rand(1,27,288,512,generator=torch.Generator().manual_seed(1))
class Last(torch.nn.Module):
    """Couleurs en dernier : la disposition attendue par les processeurs graphiques Android."""
    def __init__(s,m): super().__init__(); s.m=m
    def forward(s,x): return s.m(x.permute(0,3,1,2))
n=Last(m).eval(); y=x.permute(0,2,3,1).contiguous()
e=litert_torch.convert(n,(y,)); e.export('tracknet_f32.tflite')
with torch.no_grad(): a=n(y).numpy()
b=e(y); b=np.asarray(b); print(a.shape,b.shape,'écart max',np.abs(a-b).max())
