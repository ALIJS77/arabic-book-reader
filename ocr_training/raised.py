# raised.py part parts : raised note digits (no brackets) in the lines of mhs -> nb/rd_<part>.npz
import sys,os; sys.path.insert(0,os.path.dirname(os.path.abspath(__file__))); from marks import *
part,parts=int(sys.argv[1]),int(sys.argv[2]); b='mhs'; X=[]; M=[]
R=sorted({(r['n'],r['i']) for f in glob.glob(f'{NB}/w_?.json') for r in json.load(open(f,encoding='utf8')) if r['b']==b}); P=sorted({n for n,_ in R})[part::parts]; I={}
for n,i in R: I.setdefault(n,[]).append(i)
for n in P:
    J=json.load(open(f'{NB}/{b}/{n}.json')); u=J['unit']; p=max(6,round(.25*u)); L=[l for c in J['blocks'] if c['kind']=='paragraph' for l in c['lines']]
    for i in I[n]:
        im=Image.open(f'{NB}/l/{b}/{n}_{i}.png').convert('L'); A=np.asarray(im)<128; bl=p+max(L[i]['baseline'],round(1.65*u)); C=comps(A)
        for x0,y0,x1,y1,m in C:
            h,w=(y1-y0)/u,(x1-x0)/u
            if not (.28<h<.78 and .08<w<.62 and bl-y1>.42*u and m.sum()>.012*u*u): continue
            # nothing under it: a mark would have its letter there
            if any(o[1]>=y1-2 and o[0]<x1+.02*u and o[2]>x0-.02*u for o in C if o[4].sum()>.02*u*u): continue
            k=32/(.8*u); q=Image.fromarray((m*255).astype(np.uint8)).resize((max(1,round((x1-x0)*k)),max(1,round((y1-y0)*k))),Image.BOX); c=Image.new('L',(32,32)); c.paste(q,((32-q.width)//2,(32-q.height)//2))
            X.append(np.asarray(c)); M.append((n,i,x0,y0,x1,y1))
np.savez_compressed(f'{NB}/rd_{part}.npz',X=np.array(X),M=np.array(M)); print(part,len(P),len(X))
