# genv.py part parts [dry] : training files from readv.py. The letters of a verse are proven by the Mushaf; its marks are those the readings saw in the print
import sys,os; H0=os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0,H0)
import re,json,glob,random; from collections import Counter; from difflib import SequenceMatcher
part,parts=int(sys.argv[1]),int(sys.argv[2]); dry='dry' in sys.argv; sys.argv=['x']; from nblib import *; from verses import find; import numpy as np
os.chdir(NB+'/..'); HAR='\u064b-\u0652\u0670'; LET='\u0621-\u064a'
ROWS=[r for f in sorted(glob.glob('nb/rv/v_?.json')) for r in json.load(open(f,encoding='utf8'))['rows'] if not r['t']]
sk=lambda w:re.sub(f'[^{LET}]','',w).translate(str.maketrans('أإآىئؤة','ااايييوه'[:4]+'يوه')).replace('ء','').replace('ـ','')
lo=lambda w:sk(w).replace('ا','')
parts_of=lambda w:(re.match(f'^([^{LET}]*)(.*?)([^{LET}{HAR}]*)$',w,re.S).groups())
sm=lambda a,b:SequenceMatcher(None,a,b,False)
P={}
for r in ROWS: P.setdefault((r['b'],r['n']),[]).append(r)
def column(R):
    """readings of a line set under the first: per word of it the words of the others"""
    A=R[0].split(); Z=[[w] for w in A]
    for t in R[1:]:
        B=t.split()
        for k,i,e,x,y in sm(A,B).get_opcodes():
            if e-i==y-x: [Z[i+q].append(B[x+q]) for q in range(e-i)]
            else: [Z[q].append(None) for q in range(i,e)]
    return Z
def plain(m):
    """a Mushaf word as books write it"""
    m=re.sub(f'^([{LET}])\u0651',r'\1',m); return m.replace('\u0670','')
def seat(w,m):
    """no hamza on an alef that has none in the Mushaf («ولأ»)"""
    a=[i for i,c in enumerate(w) if re.match(f'[{LET}]',c)]; b=re.findall(f'[{LET}]',m)
    if len(a)!=len(b): return w
    w=list(w)
    for i,c in zip(a,b):
        if c=='ا' and w[i] in 'أإ': w[i]='ا'
    return ''.join(w)
st=Counter(); V=[]
for k,R in P.items():
    R.sort(key=lambda r:r['i']); C=[]; pos=[]; ctx=[]
    for j,r in enumerate(R):
        Z=column(r['r']); C.append(Z)
        for q,z in enumerate(Z): ctx.append(Counter(x for x in z if x).most_common(1)[0][0]); pos.append((j,q))
    M={}
    for v in find(ctx):
        for i,t in v['words']: M[pos[i]]=t
    for j,r in enumerate(R):
        o=[]; ok1=True; nv=0; fixed=0; full=sum(len(re.findall(f'[{HAR}]',w)) for w in r['r'][0].split())>1.2*max(1,len(r['r'][0].split()))
        for q,z in enumerate(C[j]):
            z=[x for x in z if x]; w,n=Counter(z).most_common(1)[0]; m=M.get((j,q))
            if not m:
                if n<3: ok1=False; break
                o.append(w); continue
            nv+=1; a,mm,b=parts_of(m); good=[x for x in z if lo(x)==lo(m) and len(sk(x))<=len(sk(m))]
            if good:
                w,n=Counter(good).most_common(1)[0]
                if n<2 and full: w=max(good,key=lambda x:sm(x,plain(m)).ratio())
                x0,core,x1=parts_of(w); core=seat(core,mm)
            else: core=plain(mm) if full else re.sub(f'[{HAR}]','',mm); fixed+=1
            edge=lambda f:Counter(f(parts_of(x)) for x in z).most_common(1)[0]
            (e0,n0),(e1,n1)=edge(lambda g:g[0]),edge(lambda g:g[2])
            if min(n0,n1)<3: ok1=False; break
            o.append(e0+core+e1)
        if not ok1: st['unsure']+=1; continue
        if not nv: st['no verse']+=1; continue
        if fixed>2: st['too bad']+=1; continue
        t=' '.join(o)
        if re.search(r'[(\[] |\S\( ',t+' ') : st['bracket']+=1; continue
        miss=sum(x.replace(' ','')!=t.replace(' ','') for x in r['r'][:3]); st['miss%d'%miss]+=1; V.append((r,t,[1,2,3,4][miss],fixed))
if part==0: print(len(ROWS),'lines of',len(P),'pages',dict(st),'book',Counter(r['b'] for r,*_ in V),flush=True)
if dry:
    for r,t,c,f in random.Random(3).sample([v for v in V if v[2]>1],min(30,len(V))): print(c,f,r['b'],r['n'],r['i'],'|',t,'\n        ',r['r'][0])
    sys.exit()
ok=set(open('tr/chars.txt',encoding='utf8').read())|{' '}
os.chdir(NB+'/../bk'); from synth import degrade; from mklstmf import mk; from synthv import canon
random.seed(710+part); np.random.seed(710+part); it=[]; bad=Counter()
for j,(r,t,c,f) in enumerate(V):
    if j%parts!=part: continue
    t=canon(t).replace('ـ','')
    if set(t)-ok: bad.update(set(t)-ok); continue
    im=Image.open(f"{NB}/rv/{r['b']}_{r['n']}_{r['i']}.png").convert('L')
    for v in range(c):
        x=im if v==0 else degrade(im); s=1.4 if v==0 else random.uniform(1.3,1.5); it.append((f"{r['b']}{r['n']}_{r['i']}_{v}",x.resize((round(x.size[0]*s),x.size[1]),3),t))
fs=mk(it,'../tr/datarv',marks_first=True); open(f'../tr/datarv{part}.list','w',newline='\n').write('\n'.join(os.path.abspath(f) for f in fs)+'\n'); print(part,dict(bad),len(it),len(fs))
