# rosread.py part parts model... : lines with ornate verse brackets, read piece by piece between them -> nb/ros/read<part>.json {book:n:i: [[kinds],[[r1,r2,r3] per piece]]}
import sys,json; from nblib import *
part,parts=int(sys.argv[1]),int(sys.argv[2]); M=sys.argv[3:]; G={}
for b in ('mky','mhs'):
    for f in glob.glob(f'{NB}/ros/{b}?.json'):
        for s,k,n,i,x0,x1,w in json.load(open(f)):
            if s>.7: G.setdefault((b,n,i),[]).append((x0,x1,k))
W=sorted(G)[part::parts]; o={}
for z in range(0,len(W),60):
    J=[]
    for k in W[z:z+60]:
        im=crops(k[0],k[1])[k[2]]; w,h=im.size; x=w
        for j,g in enumerate(sorted(G[k],reverse=True)+[None]):
            l=g[1]+1 if g else 0; c=im.crop((l,0,max(l+1,x),h)); x=g[0]-1 if g else 0
            if c.width<9 or sum(c.histogram()[:128])<25: J.append((k,None)); continue
            p=Image.new('L',(c.width+20,h),255); p.paste(c,(10,0)); J.append((k,p))
    F=[]
    for j,(k,im) in enumerate(J):
        if im is not None: p=f'{NB}/ros/_q{part}_{j}.png'; im.resize((round(im.width*1.4),im.height),3).save(p); F.append((j,p))
    T=[read([p for _,p in F],m,f'rq{part}') for m in M]; D={j:[t[q] for t in T] for q,(j,_) in enumerate(F)}
    for _,p in F: os.remove(p)
    for j,(k,_) in enumerate(J): o.setdefault('%s:%d:%d'%k,[[g[2] for g in sorted(G[k],reverse=True)],[]])[1].append(D.get(j,['','','']))
    json.dump(o,open(f'{NB}/ros/read3{part}.json','w',encoding='utf8'),ensure_ascii=False); print(part,len(o),'/',len(W),flush=True)
