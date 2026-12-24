# agreed readings of the rest of the book -> training lines (no test pages)
import sys,os; os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','bk')); sys.path.insert(0,'../tools3')
import json,re,random; import numpy as np
from PIL import Image
from synth import degrade; from mklstmf import mk
part,parts=int(sys.argv[1]),int(sys.argv[2]); random.seed(900+part); np.random.seed(900+part)
ok=set(open('../tr/chars.txt',encoding='utf8').read())|{' '}; TEST={3,4,60,100,110,125}
ar=lambda n:''.join(chr(0x660+int(c)) for c in str(n))
P=[p for p in json.load(open('picked.json',encoding='utf8')) if p[0] not in TEST]
R=[r for f in ('ps_0.json','ps_1.json') for r in json.load(open(f,encoding='utf8'))]
last={}
for r in R: last[r['n']]=max(last.get(r['n'],0),r['i'])
num=[(n,i) for r in R for n,i in [(r['n'],r['i'])] if n not in TEST and i==last[n] and re.fullmatch(r'[\d٠-٩ .]{0,4}',r['a']) and re.fullmatch(r'[\d٠-٩ .]{0,4}',r['b']) and (r['a']+r['b']).strip()]
D=[]
for n,i,t in P:
    if re.fullmatch(r'[\d٠-٩ .]*',t): continue
    t=re.sub(r'\s+([.،؛:!؟»])',r'\1',re.sub('[\u200e\u200f]','',t)).strip()
    if set(t)-ok: continue
    D.append((n,i,t))
D+=[(n,i,ar(n)) for n,i in num]
it=[]
for j,(n,i,t) in enumerate(D):
    if j%parts!=part: continue
    im=Image.open(f'ps/{n}_{i}_b.png').convert('L')
    it.append((f'q{n}_{i}_0',im,t)); it.append((f'q{n}_{i}_1',degrade(im),t))
fs=mk(it,'../tr/data4',marks_first=True)
open(f'../tr/data4{part}.list','w',newline='\n').write('\n'.join(os.path.abspath(f) for f in fs)+'\n'); print(part,len(D),len(num),len(it),len(fs))
