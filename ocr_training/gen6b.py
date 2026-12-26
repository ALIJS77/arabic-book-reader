# gen6b.py part parts [dry] : training files from read6.py: lines where at least three of five readings settle every word, those one of the app's models missed first
import sys,os; H0=os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0,H0)
part,parts=int(sys.argv[1]),int(sys.argv[2]); dry='dry' in sys.argv; sys.argv=['x','0','1','x']; src=open(H0+'/gennew.py',encoding='utf8').read(); D0=dry; P0=(part,parts)
exec(src[:src.index("U=defaultdict(list); st=Counter()")]); dry=D0; part,parts=P0
R6=[r for f in sorted(glob.glob(NB+'/r6/r_?.json')) for r in json.load(open(f,encoding='utf8'))]
for r in R6:
    q=[set(re.findall(f'[{LT}]+',bare(x))) for x in r['r']]; c=Counter(w for s in q for w in s); VC.update(w for w,n in c.items() if n>=4)
HC=Counter()                                   # words with their marks, as read alike by all five anywhere
for r in R6:
    c=Counter(w for x in r['r'] for w in set(re.sub('[.،؛:!؟()«»\\[\\]]','',x).split())); HC.update(w for w,n in c.items() if n>=5)
def marks(z):
    U=[re.findall(f'[^{HAR}][{HAR}]*',w) for w in z]; n0=Counter(''.join(x[0] for x in u) for u in U).most_common(1)[0]
    if n0[1]<4: return None
    U=[u for u in U if ''.join(x[0] for x in u)==n0[0]]; o=''
    for t in zip(*U):
        w,n=Counter(t).most_common(1)[0]
        if n<3: return None
        o+=w
    return o
def settle(r):
    S=[x.split() for x in r]; n,c=Counter(map(len,S)).most_common(1)[0]
    if c<4: return None,0
    S=[s for s in S if len(s)==n]; o=[]; weak=0
    for z in zip(*S):
        w,k=Counter(z).most_common(1)[0]
        if k<4:
            m=marks(z)
            if k<3 and not m: return None,0
            w=w if k>=3 else m; weak+=1
            if VC[re.sub(f'[^{LT}]','',bare(w))]<2 and len(re.sub(f'[^{LT}]','',bare(w)))>1: return None,0
        o.append(w)
    return ' '.join(o),weak
V=[]; st=Counter(); q6=random.Random(6)
for r in R6:
    b=r['b']; n5=len({x.replace(' ','') for x in r['r']}); t,weak=settle(r['r'])
    if not t: st[b,'no']+=1; continue
    miss=sum(x.replace(' ','')!=t.replace(' ','') for x in r['r'][:3])          # the three in the app
    if weak>2 or not (fine(t,1) or fine(t.replace('ژ','').replace('  ',' '),1)) or not known(t,1 if weak==0 else 2): st[b,'odd']+=1; continue
    if miss==0 and q6.random()<(.55 if b!='nah' else .3): st[b,'easy']+=1; continue
    V.append((r,t,1 if miss==0 else 2 if miss==1 else 3)); st[b,'miss%d'%miss]+=1
if part==0: print({b:{k:n for (c,k),n in sorted(st.items()) if c==b} for b in sorted({b for b,_ in st})},len(V),flush=True)
if dry:
    for r,t,c in q6.sample([v for v in V if v[2]>1],40): print(c,r['b'],r['n'],r['i'],'|',t)
    sys.exit()
os.chdir(NB+'/../bk'); from synth import degrade; from mklstmf import mk; from synthv import canon
random.seed(610+part); np.random.seed(610+part); it=[]; bad=Counter()
for j,(r,t,c) in enumerate(V):
    if j%parts!=part: continue
    t=canon(t).replace('ـ','')
    if set(t)-ok: bad.update(set(t)-ok); continue
    im=Image.open(f"{NB}/r6/{r['b']}_{r['n']}_{r['i']}.png").convert('L')
    for v in range(c):
        x=im if v==0 else degrade(im); s=1.4 if v==0 else random.uniform(1.3,1.5); it.append((f"{r['b']}{r['n']}_{r['i']}_{v}",x.resize((round(x.size[0]*s),x.size[1]),3),t))
fs=mk(it,'../tr/datar6',marks_first=True); open(f'../tr/datar6{part}.list','w',newline='\n').write('\n'.join(os.path.abspath(f) for f in fs)+'\n'); print(part,len(V),dict(bad),len(it),len(fs))
