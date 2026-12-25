# ros.py book : the ornate brackets of the verses, found by their shape -> nb/ros/<book>_<o|c>_<k>.png (picture, with room above and below as in its line)
import sys,re,glob,json,os; sys.path.insert(0,os.path.dirname(os.path.abspath(__file__))); from nblib import *; import numpy as np
sys.argv=[sys.argv[0]]+sys.argv[1:]
b=sys.argv[1]; T={'mky':(326,12),'mhs':(240,9)}[b]
def norm(a): return np.asarray(Image.fromarray(((1-a)*255).astype(np.uint8)).resize((24,40),3),np.float32)/255
def blobs(im):
    """pieces divided by empty columns, wide enough for a bracket"""
    a=np.asarray(im)<128; col=a.any(0); d=np.diff(np.concatenate(([0],col.view(np.int8),[0]))); return a,list(zip(np.flatnonzero(d==1).tolist(),np.flatnonzero(d==-1).tolist()))
def ink(a,x0,x1):
    r=np.flatnonzero(a[:,x0:x1].any(1)); return a[r[0]:r[-1]+1,x0:x1],r[0],r[-1]+1

a,B=blobs(crops('mky',326)[12]); m,_,_=ink(a,1147,1172); O=norm(1-m.astype(float)); Cc=O[:,::-1]
cor=lambda p,q:float(((p-p.mean())*(q-q.mean())).sum()/np.sqrt(((p-p.mean())**2).sum()*((q-q.mean())**2).sum()))
part,parts=int(sys.argv[2]),int(sys.argv[3]); os.makedirs(NB+'/ros',exist_ok=True); R=[]
for n in pages(b)[part::parts]:
    if n in (326,240): continue
    u=json.load(open(f'{NB}/{b}/{n}.json'))['unit']
    for i,im in enumerate(crops(b,n)):
        if im is None: continue
        a,B=blobs(im)
        for x0,x1 in B:
            w=x1-x0
            if not .5*u<w<1.3*u: continue
            m,y0,y1=ink(a,x0,x1)
            if not 1.2*u<y1-y0<2.3*u: continue
            v=norm(1-m.astype(float)); co,cc=cor(v,O),cor(v,Cc)
            if max(co,cc)>.55: R.append((round(max(co,cc),3),'o' if co>cc else 'c',n,i,x0,x1,im.width))
json.dump(R,open(f'{NB}/ros/{b}{part}.json','w')); print(b,part,len(R),sum(r[0]>.75 for r in R))
