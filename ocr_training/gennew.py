# gennew.py part parts out [dry] : training files of the 10 new books: lines three models read alike, and harder lines settled word by word by two of three
import sys,os; sys.path.insert(0,os.path.dirname(os.path.abspath(__file__))); from nblib import *
import random,numpy as np; from collections import Counter,defaultdict; sys.stdout.reconfigure(encoding='utf-8')
part,parts,out=int(sys.argv[1]),int(sys.argv[2]),sys.argv[3]; dry='dry' in sys.argv
ok=set(open(NB+'/../tr/chars.txt',encoding='utf8').read())|{' '}; HAR='\u064b-\u0652\u0670'; bare=lambda w:re.sub(f'[{HAR}ـ]','',w); LT='\u0621-\u064a'
R=[r for f in sorted(glob.glob(f'{NB}/w_*.json')) for r in json.load(open(f,encoding='utf8')) if r['b']!='subhi']
VC=Counter(re.findall(f'[{LT}]+',bare(open(NB+'/../corp/tash2.txt',encoding='utf8').read())))
for r in R:
    q=[set(re.findall(f'[{LT}]+',bare(x))) for x in r['r']]; VC.update(q[0]&q[1]&q[2])
def order(t):
    o=[]
    for w in t.split():
        if not re.search(f'[{LT}]',w) and re.match(r'[-–.،؛:!؟\])]',w) and re.search('[٠-٩]',w): w=ornum(w,True)
        o.append(w)
    # numbers next to each other were read from left to right
    N=lambda w:re.search('[٠-٩]',w) and not re.search(f'[{LT}]',w); i=0
    while i<len(o):
        j=i
        while j<len(o) and N(o[j]): j+=1
        if j-i>=2: o[i:j]=o[i:j][::-1]
        i=max(j,i+1)
    return ' '.join(o)
def fine(t,c=2):
    if c==1 and re.fullmatch('[٠-٩]{1,3}',t): return random.Random(t).random()<.5
    if re.search(r'\.{4,}|[A-Za-z|0-9"\'\\{}=<~^&@$%]|٠',re.sub('[٠-٩]+',lambda m:'1' if False else ('' if m[0]!='٠' else '٠'),t)): return False
    for w in t.split():
        if re.search('[٠-٩]',w) and re.search(f'[{LT}]',w) and not re.fullmatch(rf'[«(]?[{LT}{HAR}]+[»)]?[.،؛:!؟]*\([٠-٩]+\)[.،؛:!؟]*|\([٠-٩]+\)[{LT}{HAR}]+[.،؛:]?',w): return False
        if re.search('[٠-٩]',w) and not re.search(f'[{LT}]',w) and not re.fullmatch(r'\([٠-٩]{1,4}\)[.،؛:]*|\[[٠-٩]{1,4}\]|[٠-٩]{1,4}[-.،:]?',w): return False
    if c==2 and t.count('(')!=t.count(')') or abs(t.count('(')-t.count(')'))>1 or t.count('«')!=t.count('»') or t.count('[')!=t.count(']'): return False
    if re.search(f'([{HAR}])\\1|(?<![{LT}{HAR}])[{HAR}]|[{HAR}]{{3}}|[©_+#>*][©_+#>*]',t): return False
    if re.search(r'[٠-٩\])] [\[(]?[٠-٩]',t) and not re.match(r'\[[٠-٩]+\] [٠-٩]+- [^٠-٩]*(\([٠-٩]+\)[^٠-٩]*)?$',t): return False
    L=re.findall(f'[{LT}]',t)
    if len(L)<4 or (len(L)<8 and not re.search('[٠-٩]',t)): return False
    b=bare(t)
    if re.search('[©_+#>*]',t) and (re.search(r'(الحسن والحسين|الحسنين|النبي|الرسول|رسول الله|والنبي|اللهم|الأئمة|البيت|آل محمد) ?[©_+*]|(علي|الحسين|الباقر|الصادق|الرضا|عبد الله|جعفر) ?[#>*+]',b) or re.search(r'(^|\s)[*_>+]',t) and 'الحسن' not in b): return False
    return True
known=lambda t,n:all(VC[w]>=n or len(w)<2 for w in re.findall(f'[{LT}]+',bare(t)))
def vote(r):
    A,B,C=[x.split() for x in r]
    if not len(A)==len(B)==len(C): return None
    o=[]
    for z in zip(A,B,C):
        w,n=Counter(z).most_common(1)[0]
        if n<2: return None
        o.append(w)
    return ' '.join(o)
U=defaultdict(list); st=Counter()
for r in R:
    q=[order(x) for x in r['r']]; k=(r['b'],r['n'],r['i'])
    if len({x.replace(' ','') for x in q})==1: t,c=q[0],1
    else: t,c=vote(q),2
    if not t: st[r['b'],'no']+=1; continue
    if not fine(t,c) or (not known(t,2) if c==2 else any(len(w)>10 and VC[w]<2 for w in re.findall(f'[{LT}]+',bare(t)))): st[r['b'],'odd',c]+=1; continue
    if c==1 and not re.search(f'[٠-٩{HAR}©#>]',t) and random.Random(str(k)).random()<.3: continue
    U[r['b'],c].append((k,t,c))
CAP={1:1500,2:1500}; q=random.Random(4); V=[]
for (b,c),v in sorted(U.items()): q.shuffle(v); V+=v[:CAP[c]]; st[b,'kept',c]=len(v[:CAP[c]])
if part==0: print({k:v for k,v in sorted(st.items(),key=str)},len(V),flush=True)
if dry:
    q.shuffle(V); [print(*k,'|',t) for k,t,c in [v for v in V if v[2]==2][:45]]; sys.exit()
os.chdir(NB+'/../bk'); from synth import degrade; from mklstmf import mk; from synthv import canon
random.seed(270+part); np.random.seed(270+part); it=[]; bad=Counter()
for j,(k,t,c) in enumerate(V):
    if j%parts!=part: continue
    t=canon(t).replace('ـ','')
    if set(t)-ok: bad.update(set(t)-ok); continue
    im=Image.open(f'{NB}/l/{k[0]}/{k[1]}_{k[2]}.png').convert('L')
    for v in range(c):
        x=im if v==0 and random.random()<.7 else degrade(im); s=1.4 if v==0 else random.uniform(1.3,1.5); it.append((f'{k[0]}{k[1]}_{k[2]}_{v}',x.resize((round(x.size[0]*s),x.size[1]),3),t))
fs=mk(it,'../tr/'+out,marks_first=True); open(f'../tr/{out}{part}.list','w',newline='\n').write('\n'.join(os.path.abspath(f) for f in fs)+'\n'); print(part,len(V),dict(bad),len(it),len(fs))
