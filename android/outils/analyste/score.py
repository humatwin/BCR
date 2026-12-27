"""Compare des positions du volant aux annotations. Usage : score.py validation resultats.jsonl"""
import csv, json, sys
total=[0,0,0]
print("vidéo  visibles  détections  justes  rappel  précision  F1")
for line in open(sys.argv[2]):
    if not line.startswith("{"): continue
    r=json.loads(line); dots={int(d[0]):d for d in r["dots"]}
    rows=[[float(v) for v in x] for x in list(csv.reader(open(f"{sys.argv[1]}/{r['id']}.csv")))[1:] if len(x)==4]
    seen=[x for x in rows if x[1]>0]
    ok=sum(1 for f,_,x,y in seen if int(f) in dots and ((dots[int(f)][1]-x)**2*1280**2+(dots[int(f)][2]-y)**2*720**2)**.5<12)
    n=[len(seen),len(dots),ok]; total=[a+b for a,b in zip(total,n)]
    def show(k,n): R,P=n[2]/n[0],n[2]/max(1,n[1]); print(k,*n,f"{R:.3f} {P:.3f} {2*R*P/max(1e-9,R+P):.3f}")
    show(r["id"],n)
show("total",total)
