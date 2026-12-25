# gread.py part parts : readings by the three voting models of (a) the pieces of lines around honorific glyphs, (b) nah lines older models disagreed on -> nb/q_<part>.json
import sys,os; sys.path.insert(0,os.path.dirname(os.path.abspath(__file__))); from nblib import *
part,parts=int(sys.argv[1]),int(sys.argv[2]); LIM=int(sys.argv[3]) if len(sys.argv)>3 else 10**9
A=json.load(open(NB+'/ga.json')); B=json.load(open(NB+'/gb.json'))
for k,o in B.items():
    for q in o:
        if q[3]>.7 and k not in A: A[k]=[q]
A={k:o for k,o in A.items() if all(q[3]>=.64 for q in o)}
J=[]
def cut(k,o):
    b,n,i=k.split(':'); im=Image.open(f'{NB}/l/{b}/{n}_{i}.png').convert('L'); W,H=im.size; x=W; s=[]
    for g in sorted(o,key=lambda q:-q[0])+[None]:
        l=g[1]+1 if g else 0; s.append((l,x)); x=g[0]-3 if g else 0
    r=[]
    for l,h in s: # piece without ink = empty
        c=im.crop((l,0,max(l,h),H)); w=c.width
        if w<8 or sum(c.histogram()[:128])<25: r.append(None); continue
        p=Image.new('L',(w+20,H),255); p.paste(c,(10,0)); r.append(p)
    return r
P=[r for f in sorted(glob.glob(f'{NB}/p_*.json')) for r in json.load(open(f,encoding='utf8')) if r['b']=='nah' and len(set(r['r']))>1]
Z='q'
if os.environ.get('SECOND'): # lines where only the later templates matched something
    C=json.load(open(NB+'/gc.json')); Z='q2'; P=[]
    A={k:sorted([q for q in A.get(k,[]) if all(q[1]-8<=p[0] or q[0]+8>=p[1] for p in o)]+o) for k,o in C.items() if all(q[3]>=.64 for q in o)}
W=[('g',k) for k in sorted(A)]+[('n','%s:%d:%d'%(r['b'],r['n'],r['i'])) for r in P if '%s:%d:%d'%(r['b'],r['n'],r['i']) not in A]
if part==0: print(len(W),sum(w[0]=='g' for w in W),flush=True)
W=W[part::parts][:LIM]; o={}
for z in range(0,len(W),150):
    J=[]
    for t,k in W[z:z+150]:
        if t=='g': J+=[(k,j,c) for j,c in enumerate(cut(k,A[k]))]
        else: b,n,i=k.split(':'); J.append((k,0,Image.open(f'{NB}/l/{b}/{n}_{i}.png').convert('L')))
    F=[]
    for j,(k,q,im) in enumerate(J):
        if im is not None: p=f'{NB}/l/_{Z}{part}_{j}.png'; im.resize((round(im.width*1.4),im.height),3).save(p); F.append((j,p))
    R=[read([p for _,p in F],m,f'{Z}{part}') for m in ('D-16000','F-24000','G-5000')]
    T={j:[r[x] for r in R] for x,(j,_) in enumerate(F)}
    for j,(k,q,_) in enumerate(J): o.setdefault(k,[]).append(T.get(j,['','','']))
    for _,p in F: os.remove(p)
    json.dump(o,open(f'{NB}/{Z}_{part}.json','w',encoding='utf8'),ensure_ascii=False); print(part,len(o),'/',len(W),flush=True)
