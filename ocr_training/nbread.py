# nbread.py book model:stretch... -> nb/r_<book>.json {n,i,r:[...]}
import sys,json,os; sys.path.insert(0,os.path.dirname(os.path.abspath(__file__))); from nblib import *
b=sys.argv[1]; M=[(a.split(':')[0],float(a.split(':')[1])) for a in sys.argv[2:]]; os.makedirs(f'{NB}/l/{b}',exist_ok=True)
K=[]
for n in pages(b):
    for i,im in enumerate(crops(b,n)):
        if im is None: continue
        im.save(f'{NB}/l/{b}/{n}_{i}.png'); K.append((n,i,im))
R=[dict(n=n,i=i,r=[]) for n,i,_ in K]
for m,s in M:
    F=[]
    for n,i,im in K: p=f'{NB}/l/{b}/_{n}_{i}.png'; im.resize((round(im.size[0]*s),im.size[1]),3).save(p); F.append(p)
    for r,t in zip(R,read(F,m,b)): r['r'].append(t)
    for p in F: os.remove(p)
json.dump(R,open(f'{NB}/r_{b}.json','w',encoding='utf8'),ensure_ascii=False)
from collections import Counter; print(b,len(R),Counter(len(set(r['r'])) for r in R))
