# vote.py: several readings of each test line, words voted on. cache in nb/vote.json
import sys,io,os; sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
av=sys.argv[1:] if __name__=='__main__' else ['E-12000:1.4']; sys.argv=['x','E-12000']; H=os.path.dirname(os.path.abspath(__file__))
from nblib import *
import json,re,difflib,unicodedata,itertools
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
src=open(H+'/nbev.py',encoding='utf8').read(); exec(src[src.index('import re,difflib'):src.index("GT='gt2'")].replace("m=sys.argv[1]; s=float(sys.argv[2]) if len(sys.argv)>2 and sys.argv[2][0]!='-' else 1.4; V='-v' in sys.argv",''))
sys.stdout.reconfigure(encoding='utf-8')
L=[]
os.chdir(H+'/../bk'); from ev import norm; from reallines import lines
n1=lambda s:unicodedata.normalize('NFC',norm(s))
for pg in (3,4,60,100,110,125):
    for n,im,t in lines(pg):
        if t: L.append(('first',im.convert('L'),t))
for GT in ('gt','gt2'):
    for f in sorted(os.listdir(f'{NB}/{GT}')):
        b,n=f[:-4].split('_'); g=open(f'{NB}/{GT}/{f}',encoding='utf8').read().split('\n')
        for im,t in zip(crops(b,int(n)),g):
            if im is not None and t: L.append((GT,im,t))
C=f'{NB}/vote.json'; R=json.load(open(C,encoding='utf8')) if os.path.exists(C) else {}
def go(k):
    if k in R: return
    m,s=k.split(':'); P=[]
    for i,(_,im,_) in enumerate(L):
        p=f'{NB}/l/_v{m}{s}_{i}.png'; im.resize((round(im.size[0]*float(s)),im.size[1]),3).save(p); P.append(p)
    R[k]=read(P,m,'v'+m+s); [os.remove(p) for p in P]
K=av[0].split(',')
with ThreadPoolExecutor(6) as ex: list(ex.map(go,K))
if __name__=='__main__': json.dump(R,open(C,'w',encoding='utf8'),ensure_ascii=False)
sm=lambda a,b:difflib.SequenceMatcher(None,a,b,autojunk=False)
def vote(T):
    if len(T)==1: return T[0]
    pv=max(range(len(T)),key=lambda i:(sum(sm(T[i],t).ratio() for t in T),-i)); A=T[pv].split(); V=[[w] for w in A]
    for j,t in enumerate(T):
        if j==pv: continue
        B=t.split()
        for k,i,e,x,y in sm(A,B).get_opcodes():
            if k=='equal': [V[i+q].append(A[i+q]) for q in range(e-i)]
            elif k=='replace' and e-i==y-x: [V[i+q].append(B[x+q]) for q in range(e-i)]
            elif k in('replace','delete'):
                V[i].append(' '.join(B[x:y])); [V[q].append('') for q in range(i+1,e)]
    o=[]
    for v in V:
        c=Counter(v); top=max(c.values())
        if top*2>len(v): w=c.most_common(1)[0][0]
        else: w=max(v,key=lambda a:sum(sm(a,b).ratio() for b in v)) # no majority: the one nearest the rest
        o.append(w)
    return ' '.join(x for x in o if x)
def score(ks):
    w=Counter()
    for i,(g,_,t) in enumerate(L):
        r=vote([R[k][i] for k in ks]); f=(lambda s:n1(re.sub('[©_+#<>*]',lambda m:f' {SG[m[0]]} ',s))) if g=='first' else nf; w[g]+=diff(f(t),f(r))[0]
    return w['first'],w['gt'],w['gt2'],sum(w.values())
if __name__=='__main__':
    for k in K: print(k,score([k]))
    for n in (3,5):
        r=[]
        for c in itertools.combinations(K,n): r.append((score(c),c))
        r.sort(key=lambda x:x[0][3]); T=[x[0][3] for x in r]; print(n,'median',T[len(T)//2],'worst',T[-1]); [print('  ',*x) for x in r[:6]]
