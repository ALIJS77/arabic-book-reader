# marks.py: small ink pieces of each line of a book, for telling the harakat apart by their shape. args: book part parts
import sys,json,os,glob; sys.path.insert(0,os.path.dirname(os.path.abspath(__file__))); from nblib import *; import numpy as np
def comps(a):
    """connected pieces of a black/white picture: [x0,y0,x1,y1,mask]"""
    H,W=a.shape; par=[]; runs=[]; prev=[]
    def find(i):
        while par[i]!=i: par[i]=par[par[i]]; i=par[i]
        return i
    for y in range(H):
        d=np.diff(np.concatenate(([0],a[y].view(np.int8),[0]))); s=np.flatnonzero(d==1); e=np.flatnonzero(d==-1); cur=[]
        j=0
        for x0,x1 in zip(s.tolist(),e.tolist()):
            k=len(par); par.append(k); runs.append((y,x0,x1)); cur.append((x0,x1,k))
            for px0,px1,pk in prev:
                if px0<=x1 and px1>=x0:
                    q,r=find(pk),find(k)
                    if q!=r: par[max(q,r)]=min(q,r)
        prev=cur
    g={}
    for k,r in enumerate(runs): g.setdefault(find(k),[]).append(r)
    o=[]
    for rs in g.values():
        x0=min(r[1] for r in rs); x1=max(r[2] for r in rs); y0=rs[0][0]; y1=max(r[0] for r in rs)+1; m=np.zeros((y1-y0,x1-x0),bool)
        for y,p,q in rs: m[y-y0,p-x0:q-x0]=1
        o.append((x0,y0,x1,y1,m))
    return o
if __name__=='__main__':
    b,part,parts=sys.argv[1],int(sys.argv[2]),int(sys.argv[3]); P=[p for p in pages(b)][part::parts]; X=[]; M=[]
    for n in P:
        u=json.load(open(f'{NB}/{b}/{n}.json'))['unit']
        for i,im in enumerate(crops(b,n)):
            if im is None: continue
            for x0,y0,x1,y1,m in comps(np.asarray(im)<128):
                w,h=x1-x0,y1-y0
                if w>.95*u or h>.75*u or m.sum()<.012*u*u: continue
                k=32/(1.0*u) # one scale for all: 32 px is one unit
                q=Image.fromarray((m*255).astype(np.uint8)).resize((max(1,round(w*k)),max(1,round(h*k))),Image.BOX); c=Image.new('L',(32,32)); c.paste(q,((32-q.width)//2,(32-q.height)//2))
                X.append(np.asarray(c)); M.append((n,i,x0,y0,x1,y1))
    np.savez_compressed(f'{NB}/mk_{b}{part}.npz',X=np.array(X),M=np.array(M)); print(b,part,len(P),len(X))
