# new-book lines -> training files. args: part parts outdir books(comma) ; labels: nb/hand.txt, then lines all models agree on
import sys,os; sys.path.insert(0,os.path.dirname(os.path.abspath(__file__))); from nblib import *
import random,numpy as np; os.chdir(NB+'/../bk'); from synth import degrade; from mklstmf import mk; from synthv import canon
part,parts,out,books=int(sys.argv[1]),int(sys.argv[2]),sys.argv[3],sys.argv[4].split(','); random.seed(70+part); np.random.seed(70+part)
TEST={'hik':{36},'tuh':{228,312},'huq':{234},'nah':{406,149,630},'sir':{82}}; ok=set(open('../tr/chars.txt',encoding='utf8').read())|{' '}
H={}
if os.path.exists(f'{NB}/hand.txt'):
    for l in open(f'{NB}/hand.txt',encoding='utf8'):
        if l.strip(): k,t=l.rstrip('\n').split(' ',1); b,n,i=k.split(':'); H[b,int(n),int(i)]=t.strip()
HD=json.load(open(f'{NB}/heads.json',encoding='utf8')) if os.path.exists(f'{NB}/heads.json') else {}
from collections import Counter
HAR='\u064b-\u0652\u0670'; bare=lambda w:re.sub(f'[{HAR}]','',w); C=Counter(re.findall('[\u0621-\u064a]+',bare(open(NB+'/../corp/tash2.txt',encoding='utf8').read())))
PF=Counter()
for w,c in C.items():
    if re.search('[أإ]',w): PF[re.sub('[أإ]','ا',w)]+=c
def nohamza(t): return any('ا' in w and PF[w]>=5 and PF[w]>8*C[w] for w in re.findall('[\u0621-\u064a]+',bare(t)))
def good(t,b):
    if re.search(f'([{HAR}])\\1',t) or (b!='nah' and any(re.sub(f'[^{HAR}]','',w)=='\u0650' for w in t.split())): return False
    if re.search(f'(?<![\u0621-\u064a{HAR}])[{HAR}]|[{HAR}]{{3}}',t) or (b!='huq' and nohamza(t)): return False
    if re.search('[٠-٩0-9]',re.sub(r'\([٠-٩]{1,2}\)','',t)) and not (b=='sir' and re.search(r'ج [٠-٩]',t)): return False
    L=re.findall('[\u0621-\u064a]',t)
    if len(L)<8 or len(L)<.6*len(re.sub('[\\s\u064b-\u0652\u0670]','',t)): return False
    if t.count('(')!=t.count(')') or t.count('«')!=t.count('»') or t.count('"')%2: return False
    return not re.search('[\u0621-\u064a»«!][٠-٩0-9]|[٠-٩0-9][\u0621-\u064a»«!]|[|<>#+*]',t)
U=[]
ALL=[r for f in sorted(glob.glob(f'{NB}/p_*.json')) for r in json.load(open(f,encoding='utf8'))]
for b in books:
    for r in (r for r in ALL if r['b']==b):
        k=(b,r['n'],r['i'])
        if b=='hik': r['r']=[re.sub(r'(?<!\S)(?:يِ?خِ?|خِ?خ?|[٤٢]?خ|يم|ي|م)(?!\S)','في',x) for x in r['r']]
        if r['n'] in TEST[b]: continue
        if k in H:
            if H[k]!='-': U.append((k,H[k],8 if b=='nah' else 5))
        elif '%s:%d:%d'%k in HD: U.append((k,HD['%s:%d:%d'%k],{'hik':3,'nah':2}.get(b,1)))
        elif len(set(r['r']))==1 and good(r['r'][0],b): U.append((k,r['r'][0],2 if len(re.findall(f'[{HAR}]',r['r'][0]))>.5*len(re.findall('[\u0621-\u064a]',r['r'][0])) else 1))
# plain lines the models already read alike teach little more: a share of them is enough
MAX={'huq':3000,'tuh':3000,'nah':4500}; q=random.Random(9)
for b,m in MAX.items():
    e=[u for u in U if u[0][0]==b and u[2]==1 and '%s:%d:%d'%u[0] not in HD]
    if len(e)>m: drop={u[0] for u in q.sample(e,len(e)-m)}; U=[u for u in U if u[0] not in drop]
if 'dry' in sys.argv:
    print(Counter((k[0],c) for k,_,c in U)); random.shuffle(U); 
    for k,t in [(k,t) for k,t,c in U if c==1][:40]: print(*k,t)
    sys.exit()
it=[]; bad=0
for j,(k,t,c) in enumerate(U):
    if j%parts!=part: continue
    t=canon(t).replace('ـ','')
    if set(t)-ok: bad+=1; continue
    im=Image.open(f'{NB}/l/{k[0]}/{k[1]}_{k[2]}.png').convert('L')
    for v in range(c):
        x=im if v==0 and random.random()<.7 else degrade(im); s=1.4 if v==0 else random.uniform(1.3,1.5)
        it.append((f'{k[0]}{k[1]}_{k[2]}_{v}',x.resize((round(x.size[0]*s),x.size[1]),3),t))
fs=mk(it,'../tr/'+out,marks_first=True); open(f'../tr/{out}{part}.list','w',newline='\n').write('\n'.join(os.path.abspath(f) for f in fs)+'\n'); from collections import Counter as K; print(K((k[0],c) for k,_,c in U)) if part==0 else 0; print(part,len(U),bad,len(it),len(fs))
