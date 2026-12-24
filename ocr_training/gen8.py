# hand-corrected + agreed lines (3 models) -> widened training lines. args part parts
import sys,os; os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','bk')); sys.path.insert(0,'../tools3')
import json,re,random; import numpy as np
from PIL import Image; from synth import degrade; from mklstmf import mk; from reallines import lines
part,parts=int(sys.argv[1]),int(sys.argv[2]); random.seed(80+part); np.random.seed(80+part)
ok=set(open('../tr/chars.txt',encoding='utf8').read())|{' '}; TEST={3,4,60,100,110,125}
ar=lambda n:''.join(chr(0x660+int(c)) for c in str(n))
H={}
for l in open('hand.txt',encoding='utf8'):
    k,t=l.rstrip('\n').split(' ',1); H[tuple(map(int,k.split(':')))]=t
A,D=json.load(open('m3.json',encoding='utf8')); it=[]; bad=0
last={}
for r in A+D: last[r['n']]=max(last.get(r['n'],0),r['i'])
U=[]
for r in A+D:
    k=(r['n'],r['i']); n=r['n']
    if n in TEST or n in (1,2,160): continue
    if k in H: U.append((k,H[k],5)); continue
    if k[1]==last[n] and all(len(x)<=5 and not re.search('[\u0621-\u064a]{2}',x) for x in r['r']): U.append((k,ar(n),2)); continue
    if len(set(r['r']))==1 and len(r['r'][0])>4: U.append((k,r['r'][0],2))
for n in list(range(5,13))+[14,18,22,26,34,42,50,70,80,90]:
    for nm,im,t in lines(n):
        if t: U.append(((nm,im),t.replace('ـ ','- ').replace('ـ',''),4))
for j,(k,t,c) in enumerate(U):
    if j%parts!=part: continue
    if set(t)-ok: bad+=1; print(k[:1],set(t)-ok); continue
    im=k[1] if isinstance(k[0],str) else Image.open(f'r3/{k[0]}_{k[1]}.png').convert('L'); nm=k[0] if isinstance(k[0],str) else f'{k[0]}_{k[1]}'
    for v in range(c):
        x=im if v==0 else degrade(im); s=1.4 if v==0 else random.uniform(1.3,1.5)
        it.append((f'r{nm}_{v}',x.resize((round(x.size[0]*s),x.size[1]),3),t))
fs=mk(it,'../tr/data8',marks_first=True)
open(f'../tr/data8{part}.list','w',newline='\n').write('\n'.join(os.path.abspath(f) for f in fs)+'\n'); print(part,len(U),bad,len(it),len(fs))
