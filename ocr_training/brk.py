# lines of a book whose picture has a square bracket: tall straight stem with two serifs. args: book part parts
import sys,os,json; sys.path.insert(0,os.path.dirname(os.path.abspath(__file__))); from marks import *
b,part,parts=sys.argv[1],int(sys.argv[2]),int(sys.argv[3]); o={}
for n in pages(b)[part::parts]:
    u=json.load(open(f'{NB}/{b}/{n}.json'))['unit']
    for i,im in enumerate(crops(b,n)):
        if im is None: continue
        for x0,y0,x1,y1,m in comps(np.asarray(im)<128):
            w,h=x1-x0,y1-y0
            if not (1.05*u<h<1.9*u and .15*u<w<.55*u): continue
            c=m.mean(0); s=max(2,round(.3*w)); L,R=c[:s].max(),c[-s:].max(); t=m[:max(2,h//10)].any(0).mean(); d=m[-max(2,h//10):].any(0).mean(); mid=m[h//5:-h//5].any(0).mean()
            if max(L,R)>.93 and t>.8 and d>.8 and mid<.62: o.setdefault(f'{b}:{n}:{i}',[]).append(('[' if R>L else ']',int(x0),int(y0),int(x1),int(y1)))
json.dump(o,open(f'{NB}/brk_{b}{part}.json','w')); print(b,part,len(o))
