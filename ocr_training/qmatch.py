# qmatch.py: the words between verse brackets, proven by the Quran text. verse(readings) -> text or None
import os,re,unicodedata
from collections import Counter,defaultdict
nfc=lambda t:unicodedata.normalize('NFC',t)
M='\u064b-\u0652\u0670\u0653'
def sk(w):
    w=re.sub(f'[{M}ـ]','',nfc(w)); return re.sub('ء','',w.translate(str.maketrans('أإآٱىئؤة','اااايايوه'[:3]+'ا'+'ييوه')))
Q=[]
for l in open(os.environ['QURAN_TXT'],encoding='utf8'):
    l=l.strip()
    if not l or l[0]=='#': continue
    Q+=[w for w in nfc(l.split('|')[-1]).split() if re.search('[ء-ي]',w)]
K=[sk(w) for w in Q]; I=defaultdict(list)
for i,k in enumerate(K): I[k].append(i)
def cl(w):
    """letters with their marks"""
    return re.findall(f'[^{M}][{M}]*',nfc(w))
VOW=set('\u064b\u064c\u064d\u064e\u064f\u0650')
def fit(w,q):
    """w mended by q (hamza on alef that q has not), or None if letters or vowels disagree"""
    a,b=cl(w),cl(q)
    a2=[x for x in a if x[0]!='ـ']
    if len(a2)!=len(b): return None
    o=''
    for x,y in zip(a2,b):
        c,d=x[0],y[0]
        if c!=d:
            if d in 'اٱ' and c in 'أإآ': c='ا'          # models draw a hamza that is not there
            elif c=='ا' and d in 'أإآٱ': pass            # books leave it out
            elif {c,d}=={'ي','ى'} : pass
            elif c in 'أإ' and d in 'أإ': return None
            else: return None
        v,u=set(x[1:]),set(y[1:])
        if (v&VOW)-u and not (d in 'اٱ' or (len(o)==0)): return None
        if '\u0651' in v and '\u0651' not in u and len(o)>0: return None
        if '\u0652' in v and u&VOW: return None
        o+=c+x[1:]
    return o
PU='.،؛:!؟»«"()…'
def verse(R):
    W=[r.split() for r in R]; n=len(W[0])
    if n==0 or any(len(w)!=n for w in W): return None
    Z=[[(re.match(f'[{re.escape(PU)}]*',w)[0],w.strip(PU),w[len(w.rstrip(PU)):]) for w in z] for z in zip(*W)]
    S=[{sk(x[1]) for x in z} for z in Z]; c=Counter()
    for i,s in enumerate(S):
        for k in s:
            for p in I.get(k,()): c[p-i]+=1
    best=None
    for p,_ in c.most_common(40):
        if p<0 or p+n>len(Q): continue
        o=[]
        for z,q in zip(Z,Q[p:p+n]):
            f=[a+y+b for a,x,b in z if x for y in [fit(x,q)] if y]
            if not f: break
            w,n=Counter(f).most_common(1)[0]; L=[cl(y) for y in f if len(cl(y))==len(cl(w)) and [c[0] for c in cl(y)]==[c[0] for c in cl(w)]]
            # marks: all that any reading saw, since each agrees with the Quran (a mark is lost more often than invented)
            o.append((''.join(z2[0][0]+''.join(sorted({m for x in z2 for m in x[1:]},key=lambda m:(m!='\u0651',m))) for z2 in zip(*L)),n))
        else:
            s=sum(x[1] for x in o)
            if best is None or s>best[0]: best=(s,' '.join(x[0] for x in o))
    return best and best[1]
