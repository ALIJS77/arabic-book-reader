# glyph.py : finds the honorific glyphs (one drawn sign = several words) in the cut lines by template. -> nb/glyphs.json {b:n:i [[x0,x1,name,score]..]}
import sys,os; sys.path.insert(0,os.path.dirname(os.path.abspath(__file__))); from nblib import *
import numpy as np
from concurrent.futures import ProcessPoolExecutor
G=json.load(open(NB+'/'+os.environ.get('TPL','gtpl.json'),encoding='utf8')) # [name, book, page, line, x0, x1]
def load(b,n,i): return (255-np.array(Image.open(f'{NB}/l/{b}/{n}_{i}.png').convert('L'),np.float32))/255
def prep():
    o=[]
    for name,b,n,i,x0,x1 in G:
        a=load(b,n,i)[:,x0:x1]; ys=np.where((a>.5).any(1))[0]; o.append((name,b,a[ys[0]:ys[-1]+1]))
    return o
TP=None
def small(a): h,w=a.shape[0]//2*2,a.shape[1]//2*2; a=a[:h,:w]; return (a[::2,::2]+a[1::2,::2]+a[::2,1::2]+a[1::2,1::2])/4
def ncc(a,t):
    H,W=a.shape; h,w=t.shape
    if H<h or W<w: return None
    s=(H+h,W+w); F=np.fft.rfft2(a,s); z=t-t.mean(); c=np.fft.irfft2(F*np.conj(np.fft.rfft2(z,s)),s)[:H-h+1,:W-w+1]
    def box(q): q=np.pad(q.cumsum(0).cumsum(1),((1,0),(1,0))); return q[h:,w:]-q[:-h,w:]-q[h:,:-w]+q[:-h,:-w]
    m=box(a.astype(np.float64)); v=box(a.astype(np.float64)**2)-m*m/(h*w); return c/np.sqrt(np.maximum(v,1e-3)*(z*z).sum()+1e-9)*(v>.25*(z*z).sum())
def one(k):
    global TP
    if TP is None: TP=[(n,b,small(t)) for n,b,t in prep()]
    b,n,i=k; a=small(load(b,n,i)); C=[]
    for name,tb,t in TP:
        if tb!=b or name not in os.environ.get('ONLY','ASMTFLR'): continue
        c=ncc(a,t)
        if c is None: continue
        m=c.max(0)
        for x in np.where(m>TH)[0]: C.append((float(m[x]),2*int(x),2*int(x)+2*t.shape[1],name))
    C.sort(reverse=True); o=[]
    for s,x0,x1,name in C:
        if all(x1-8<=p[0] or x0+8>=p[1] for p in o): o.append([x0,x1,name,round(s,3)])
    return k,sorted(o)
TH=.55
if __name__=='__main__':
    ks=[(b,*map(int,os.path.basename(f)[:-4].split('_'))) for b in sys.argv[1].split(',') for f in glob.glob(f'{NB}/l/{b}/[0-9]*.png')]
    if len(sys.argv)>2: P=set(map(int,sys.argv[2].split(','))); ks=[k for k in ks if k[1] in P]
    if os.environ.get('KNOWN'): Q=json.load(open(NB+'/glyphs1.json')); ks=[k for k in ks if '%s:%d:%d'%k in Q]
    with ProcessPoolExecutor(6) as ex: R={'%s:%d:%d'%k:o for k,o in ex.map(one,ks,chunksize=100) if o}
    json.dump(R,open(NB+'/'+os.environ.get('OUT','glyphs.json'),'w',encoding='utf8')); print(len(ks),len(R))
