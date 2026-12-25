# genhard.py part parts out [dry] : training files of the vowelled book (labels proven by the text, mkfix_s.py) and of the verse brackets (rosread.py)
import sys,os; H0=os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0,H0)
dry='dry' in sys.argv; a=sys.argv[1:4]; sys.argv=['x',a[0],a[1],a[2]]; src=open(H0+'/gennew.py',encoding='utf8').read(); D0=dry; exec(src[:src.index("U=defaultdict(list); st=Counter()")]); dry=D0
def lv(z):
    """three readings of a word that differ only in marks: each letter's marks as two have them"""
    U=[re.findall(f'[^{HAR}][{HAR}]*',w) for w in z]
    if len({''.join(x[0] for x in u) for u in U})!=1: return None
    o=''
    for t in zip(*U):
        w,n=Counter(t).most_common(1)[0]
        if n<2: return None
        o+=w
    return o
def vote(r):
    A,B,C=[x.split() for x in r]; o=[]
    if not len(A)==len(B)==len(C): return None
    for z in zip(A,B,C):
        w,n=Counter(z).most_common(1)[0]; w=w if n>=2 else lv(z)
        if not w: return None
        o.append(w)
    return ' '.join(o)
from qmatch import verse
V=[]; st=Counter(); BAD=[]
RK=set(json.load(open(f'{NB}/rdkeys.json'))); DAG={}; [DAG.update(json.load(open(f))) for f in glob.glob(f'{NB}/dag_?.json')]
LA=r'(?<![\u0621-\u064a])([وفأ]?)(ل|م)أ(?![\u0621-\u064a])'; mend=lambda t:re.sub(LA,'\\1\\2اٰ',t)
RB=set()
for f in glob.glob(f'{NB}/ros/mhs?.json'): RB|={f'mhs:{x[2]}:{x[3]}' for x in json.load(open(f)) if x[0]>.6}
low=lambda k,t:DAG.get(k,0)>t.count('ٰ')          # the picture has a small alef the text does not
from marks import comps
X0={}
for p in range(4):
    for n,i,x0,y0,x1,y1 in np.load(f'{NB}/rd_{p}.npz')['M'].tolist(): X0.setdefault(f'mhs:{n}:{i}',[]).append(x0)
def tail(k):
    """what stands left of the last number: '' or a full stop; None if neither"""
    b,n,i=k.split(':'); im=np.asarray(Image.open(f'{NB}/l/{b}/{n}_{i}.png').convert('L'))<128; u=json.load(open(f'{NB}/{b}/{n}.json'))['unit']
    C=[c for c in comps(im) if c[2]<=min(X0[k])+.1*u and c[4].sum()>.006*u*u]
    if not C: return ''
    return '.' if len(C)==1 and C[0][2]-C[0][0]<.3*u and C[0][3]-C[0][1]<.3*u else None
# 1: raised note numbers
for f in glob.glob(f'{NB}/ros/rd?.json'):
    for k,(g,P) in json.load(open(f,encoding='utf8')).items():
        if k in RB: st['rd','verse']+=1; continue
        t=''; why=''
        for j,r in enumerate(P):
            if any(r):
                w,c=Counter(r).most_common(1)[0]; w=w if c>=2 else vote(r)
                if not w: why='differ'; break
                if j and not re.match(r'\s*[«(]?[\u0621-\u064a]|\s*[.،؛:!؟»)-]+(\s|$)',w): why='odd piece'; break
                if re.search(r'[٠-٩"\'*#©_+<>]',re.sub(r'\([٠-٩]+\)|^\[[٠-٩]+\] [٠-٩]+-|^[٠-٩]+-','',w)): why='other number'; break
                t+=' '+w
            elif j==len(g):
                w=tail(k)
                if w is None: why='tail?'; break
                t+=w
            if j<len(g): t+=' '+g[j]
        if why: st['rd',why]+=1; continue
        t=re.sub(r'([٠-٩]) ([.،؛:!؟»)])',r'\1\2',mend(re.sub(' +',' ',t.strip()))); z=re.sub(r'(?<![(\[٠-٩]) [٠-٩]+(?=[\s.،؛:!؟»)]|$)','',t)
        if not fine(z,1) or not known(z,2) or low(k,t) or re.match('[٠-٩] ',t): st['rd','odd']+=1; continue
        b,n,i=k.split(':'); V.append(((b,int(n),int(i)),t,4)); st['rd','ok']+=1
# 2: lines with «لاٰ», which the models take for «لأ»
for r in R:
    k=f"{r['b']}:{r['n']}:{r['i']}"
    if r['b']!='mhs' or k in RK or k in RB: continue
    q=[order(x) for x in r['r']]; w,c=Counter(q).most_common(1)[0]; w=w if c>=2 else vote(q)
    if not w or not re.search(LA,w): continue
    t=mend(w)
    if not fine(t,1) or not known(t,2) or low(k,t): st['la','odd']+=1; continue
    V.append((('mhs',r['n'],r['i']),t,3)); st['la','ok']+=1
if part==0: print(dict(st),len(V),flush=True)
if dry:
    pass
    random.seed(3); [print(*k,'|',t) for k,t,c in random.sample([v for v in V ],45)]; sys.exit()
"""the rest as in gennew.py"""
exec(src[src.index("os.chdir(NB+'/../bk')"):].replace("im=Image.open(f'{NB}/l/{k[0]}/{k[1]}_{k[2]}.png').convert('L')","q=f'{NB}/l/{k[0]}/{k[1]}_{k[2]}.png'; im=Image.open(q).convert('L') if os.path.exists(q) else crops(k[0],k[1])[k[2]]"))
