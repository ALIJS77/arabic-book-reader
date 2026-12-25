# glread.py part parts model... : lines with honorific glyphs, read piece by piece between them -> nb/ros/gl<part>.json {b:n:i:[[signs],[[r1,r2,r3] per piece]]}
import sys,json; from nblib import *; from collections import defaultdict
part,parts=int(sys.argv[1]),int(sys.argv[2]); M=sys.argv[3:]
SG={1:'#',22:'#',4:'>',8:'+',13:'_',12:'_',6:'6'}; SG.update({j:'©' for j in (0,2,3,5,7,9,10,14,15,18,19,21,16,17,20,24,25)})
O={}; [O.update(json.load(open(f))) for f in glob.glob(f'{NB}/gl_?.json')]
RD={f"{r['b']}:{r['n']}:{r['i']}":r['r'] for f in glob.glob(f'{NB}/w_?.json') for r in json.load(open(f,encoding='utf8'))}
G=defaultdict(list)
for (k,x0,x1,_,_),c in json.load(open(f'{NB}/glc.json')): G[k].append((x0,x1,SG.get(c,'')))
W=[]
for k,g in G.items():
    if len(g)!=len(O[k]) or not all(x[2] for x in g): continue
    want=''.join(x[2] for x in sorted(g,reverse=True))
    if k[:3]!='mky' and all(''.join(re.findall('[©_+#>*]',x))==want for x in RD[k]): continue   # already read right by all
    W.append(k)
W=sorted(W)[part::parts]; o={}
for z in range(0,len(W),50):
    J=[]
    for k in W[z:z+50]:
        b,n,i=k.split(':'); im=Image.open(f'{NB}/l/{b}/{n}_{i}.png').convert('L'); w,h=im.size; x=w; g=sorted(G[k],reverse=True)
        for q in g+[None]:
            l=q[1] if q else 0; c=im.crop((l,0,max(l+1,x),h)); x=q[0] if q else 0
            if c.width<6 or sum(c.histogram()[:128])<8: J.append((k,None)); continue
            p=Image.new('L',(c.width+20,h),255); p.paste(c,(10,0)); J.append((k,p))
    F=[]
    for j,(k,im) in enumerate(J):
        if im is not None: p=f'{NB}/ros/z{part}_{j}.png'; im.resize((round(im.width*1.4),im.height),3).save(p); F.append((j,p))
    T=[read([p for _,p in F],m,f'gz{part}') for m in M]; D={j:[t[q] for t in T] for q,(j,_) in enumerate(F)}
    for _,p in F: os.remove(p)
    for j,(k,_) in enumerate(J): o.setdefault(k,[[x[2] for x in sorted(G[k],reverse=True)],[]])[1].append(D.get(j,['','','']))
    json.dump(o,open(f'{NB}/ros/gz{part}.json','w',encoding='utf8'),ensure_ascii=False); print(part,len(o),'/',len(W),flush=True)
