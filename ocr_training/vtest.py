# verse lines of the pages kept for testing (readv.py, t=1): the letters of the verse words against the Mushaf. places are found from all readings together, so no model is favoured
import sys,json,glob,re,os,itertools; sys.path.insert(0,'tools3'); sys.argv=['x','0','1','dry']; src=open('tools3/genv.py',encoding='utf8').read().replace('__file__',"'"+os.path.abspath('tools3/genv.py').replace('\\','/')+"'"); src=src[:src.index('st=Counter(); V=[]')].replace("if not r['t']]","if r['t']]"); exec(src)
from PIL import Image; from concurrent.futures import ThreadPoolExecutor
MS=['L-16000','T-24000','V-24000','X-8000','X-16000','X-24000','Y-8000','Y-16000','Y-24000']; C='nb/vtest.json'; D=json.load(open(C,encoding='utf8')) if os.path.exists(C) else {}
for r in ROWS: r['k']=f"{r['b']}_{r['n']}_{r['i']}"
F=[]
for r in ROWS:
    p=os.path.abspath(f"nb/rv/_t{r['k']}.png")
    if not os.path.exists(p): im=Image.open(f"nb/rv/{r['k']}.png"); im.resize((round(im.width*1.4),im.height),3).save(p)
    F.append(p)
def go(m):
    if m not in D: D[m]=dict(zip([r['k'] for r in ROWS],read(F,m,'vt'+m)))
with ThreadPoolExecutor(5) as ex: list(ex.map(go,MS))
json.dump(D,open(C,'w',encoding='utf8'),ensure_ascii=False)
import subprocess
sv=sys.argv; sys.argv=['x']; import vote as v; os.chdir(NB+'/..')
loc={}   # line -> positions of verse words in the first reading, with the Mushaf word
P={}
for r in ROWS: P.setdefault((r['b'],r['n']),[]).append(r)
for k,R in P.items():
    R.sort(key=lambda r:r['i']); ctx=[]; pos=[]
    for r in R:
        t=v.vote(r['r']).split()
        for q,w in enumerate(t): ctx.append(w); pos.append(r['k'])
    for u in find(ctx):
        for i,w in u['words']: loc.setdefault(pos[i],[]).append(w)
tot=sum(map(len,loc.values())); print(len(ROWS),'lines',len(P),'pages',tot,'verse words')
def wrong(rd):
    n=0
    for k,W in loc.items():
        a=[lo(w) for w in W]; b=[lo(w) for w in rd(k).split() if sk(w)]
        ok=sum(j-i for o,i,j,_,_ in sm(a,b).get_opcodes() if o=='equal'); n+=len(a)-ok
    return n
for m in MS: print(m,wrong(lambda k:D[m][k]))
for T in [('L-16000','T-24000','U-24000')] if 'U-24000' in D else []: pass
res=sorted((wrong(lambda k:v.vote([D[m][k] for m in T])),T) for T in itertools.combinations(MS,3)); print('app now',wrong(lambda k:v.vote([D[m][k] for m in ('L-16000','T-24000','V-24000')])))
for n,T in res[:14]: print(n,*T)
json.dump([[n,T] for n,T in res],open('nb/vtestr.json','w'))
