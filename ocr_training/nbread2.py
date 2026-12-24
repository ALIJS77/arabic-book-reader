# nbread2.py part parts model:stretch... : read all cut pages of all books -> nb/p_<part>.json
import sys,json; from nblib import *
part,parts=int(sys.argv[1]),int(sys.argv[2]); M=[(a.split(':')[0],float(a.split(':')[1])) for a in sys.argv[3:]]; R=[]
P=[(b,n) for b in BOOKS for n in pages(b)][part::parts]
for c in range(0,len(P),8):
    K=[]
    for b,n in P[c:c+8]:
        for i,im in enumerate(crops(b,n)):
            if im is None: continue
            im.save(f'{NB}/l/{b}/{n}_{i}.png'); K.append((b,n,i,im))
    Q=[dict(b=b,n=n,i=i,r=[]) for b,n,i,_ in K]
    for m,s in M:
        F=[]
        for b,n,i,im in K: p=f'{NB}/l/{b}/_{n}_{i}.png'; im.resize((round(im.size[0]*s),im.size[1]),3).save(p); F.append(p)
        for r,t in zip(Q,read(F,m,f'part{part}')): r['r'].append(t)
        for p in F: os.remove(p)
    R+=Q; json.dump(R,open(f'{NB}/p_{part}.json','w',encoding='utf8'),ensure_ascii=False)
    if part==0: print(c,len(P),flush=True)
print('part',part,len(R))
