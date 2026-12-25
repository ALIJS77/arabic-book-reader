# glyph2.py: lines whose picture has an honorific glyph (a dense tangle, wide as a word). score(im,u) = number of such boxes
import sys,os; sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
import numpy as np
def boxes(im,u):
    a=np.asarray(im.convert('L'))<128; col=a.any(0); o=[]
    d=np.diff(np.concatenate(([0],col.view(np.int8),[0]))); s=np.flatnonzero(d==1); e=np.flatnonzero(d==-1); g=[]
    for x0,x1 in zip(s,e):
        if g and x0-g[-1][1]<.12*u: g[-1][1]=x1
        else: g.append([x0,x1])
    for x0,x1 in g:
        w=x1-x0
        if w<1.0*u: continue
        W=int(1.1*u); best=0
        for x in range(x0,max(x0+1,x1-W+1),max(1,int(.15*u))):
            m=a[:,x:x+W]; r=(np.diff(m.astype(np.int8),axis=1)==1).sum(1); r=np.sort(r)[-max(3,int(.8*u)):]
            c=(np.diff(m.astype(np.int8),axis=0)==1).sum(0); best=max(best,r.mean()*c.mean())
        o.append((float(best),int(x0),int(x1)))
    return o
