# rehard.py part parts model... : lines of the new books on which the three first models did not agree, read again by the new ones -> nb/wh_<part>.json
import sys,json; from nblib import *
part,parts=int(sys.argv[1]),int(sys.argv[2]); M=sys.argv[3:]
R=[r for f in sorted(glob.glob(f'{NB}/w_?.json')) for r in json.load(open(f,encoding='utf8')) if r['b']!='subhi']
R=[r for r in R if len({x.replace(' ','') for x in r['r']})>1 and any(len(x)>8 for x in r['r'])][part::parts]; o=[]
print(part,len(R),flush=True)
for c in range(0,len(R),150):
    F=[]
    for j,r in enumerate(R[c:c+150]):
        im=Image.open(f"{NB}/l/{r['b']}/{r['n']}_{r['i']}.png").convert('L'); p=f'{NB}/ros/h{part}_{j}.png'; im.resize((round(im.width*1.4),im.height),3).save(p); F.append(p)
    T=[read(F,m,f'wh{part}') for m in M]
    for p in F: os.remove(p)
    o+=[dict(b=r['b'],n=r['n'],i=r['i'],r=[t[j] for t in T],q=r['r']) for j,r in enumerate(R[c:c+150])]
    json.dump(o,open(f'{NB}/wh_{part}.json','w',encoding='utf8'),ensure_ascii=False); print(part,len(o),'/',len(R),flush=True)
