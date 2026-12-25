# v6.py models(comma) : votes of three on all proven pages, the new books (gt3) too. caches: vote.json, vote3.json
import sys,itertools,json; A=sys.argv[1].split(','); sys.argv=['x']; sys.path.insert(0,'tools3'); import vote as v
from collections import Counter
bk=[]
for GT in ('gt','gt2'):
    for f in sorted(v.os.listdir(f'{v.NB}/{GT}')):
        b,n=f[:-4].split('_'); g=open(f'{v.NB}/{GT}/{f}',encoding='utf8').read().split('\n'); bk+=[b for im,t in zip(v.crops(b,int(n)),g) if im is not None and t]
bk=['first']*(len(v.L)-len(bk))+bk
ks=[m+':1.4' for m in A]
with v.ThreadPoolExecutor(4) as ex: list(ex.map(v.go,[k for k in ks if k not in v.R]))
json.dump(v.R,open(v.C,'w',encoding='utf8'),ensure_ascii=False); L1,R1=v.L,v.R
L3=[]; b3=[]
for f in sorted(v.os.listdir(f'{v.NB}/gt3')):
    b,n=f[:-4].split('_'); g=open(f'{v.NB}/gt3/{f}',encoding='utf8').read().split('\n')
    for im,t in zip(v.crops(b,int(n)),g):
        if im is not None and t: L3.append(('gt3',im,t)); b3.append(b)
C3=f'{v.NB}/vote3.json'; R3=json.load(open(C3,encoding='utf8')) if v.os.path.exists(C3) else {}
v.L[:]=L3 if False else v.L; L1=list(v.L); v.L=L3; v.R=R3
with v.ThreadPoolExecutor(4) as ex: list(ex.map(v.go,[k for k in ks if k not in R3]))
json.dump(R3,open(C3,'w',encoding='utf8'),ensure_ascii=False)
sp=lambda s:v.re.sub('[©_+#<>*]',lambda m:f' {v.SG[m[0]]} ',s); M={}
def err(c):
    w=Counter()
    for L,R,B in ((L1,R1,bk),(L3,R3,['3'+x for x in b3])):
        for i,(g,_,t) in enumerate(L):
            r=tuple(R[k][i] for k in c); q=(B[0][0]=='3',i,tuple(sorted(r)))
            if q not in M: f=(lambda s:v.n1(sp(s))) if g=='first' else v.nf; M[q]=v.diff(f(t),f(v.vote(list(r))))[0]
            w[B[i]]+=M[q]
    return w
old=lambda w:sum(x for b,x in w.items() if b[0]!='3'); new=lambda w:sum(x for b,x in w.items() if b[0]=='3')
for k in ks: w=err([k]); print(k,old(w),new(w),flush=True)
base=err([m+':1.4' for m in ('D-16000','H-15000','J-30000')]) if all(m in A for m in ('D-16000','H-15000','J-30000')) else None
if base: print('APP NOW',old(base),new(base),dict(base))
r=sorted((old(w)+new(w),old(w),new(w),c,dict(w)) for c in itertools.combinations(ks,3) for w in [err(c)])
print('words',sum(len(t.split()) for _,_,t in L1),sum(len(t.split()) for _,_,t in L3))
for x in r[:12]: print(x[0],x[1],x[2],*[k[:-4] for k in x[3]],x[4],'worse:',[b for b in x[4] if base and x[4][b]>base[b]])
