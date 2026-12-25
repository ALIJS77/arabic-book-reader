# raisedread.py part parts model... : lines of mhs with raised note digits, read piece by piece between them -> nb/ros/rd<part>.json ; also nb/rdkeys.json: every line with one
import sys,json,numpy as np; from nblib import *; from collections import defaultdict
part,parts=int(sys.argv[1]),int(sys.argv[2]); M=sys.argv[3:]
F=[np.load(f'{NB}/rd_{p}.npz') for p in range(4)]; X=np.concatenate([f['X'] for f in F]); Z=np.load(f'{NB}/rdc.npz'); a=Z['a']; POS=Z['M']; d=Z['d']
DGT={2:'٧',5:'٢',20:'٢',6:'٣',13:'٣',8:'٤',12:'٤',9:'٥',15:'١',22:'١',19:'٦',18:'x',11:'?',7:'?'}
lim={k:np.quantile(d[a==k],.93) for k in DGT}; G=defaultdict(list)
def runs(r): return int((np.diff(np.concatenate(([0],(r>110).astype(int),[0])))==1).sum())
for x,k,(n,i,x0,y0,x1,y1),e in zip(X,a.tolist(),POS.tolist(),d):
    if k not in DGT: continue
    y=np.flatnonzero((x>110).any(1)); lo=x[y[-1]-max(1,(y[-1]-y[0])//5)]; hi=x[y[0]+1]; two=runs(lo)==2 and runs(hi)==1
    v=DGT[k]
    if k in (18,19) : v='٨' if two else ('٦' if k==19 else None)
    if v is None: continue
    if e>lim[k]: v='?'
    G[f'mhs:{n}:{i}'].append((x0,x1,v))
if part==0: json.dump(sorted(G),open(f'{NB}/rdkeys.json','w')); from collections import Counter; print(len(G),Counter(x[2] for g in G.values() for x in g),flush=True)
W=[]
for k,g in G.items():
    if any(x[2]=='?' for x in g): continue
    u=json.load(open(f'{NB}/mhs/{k.split(":")[1]}.json'))['unit']; g=sorted(g); o=[]
    for x in g:
        if o and x[0]-o[-1][1]<.17*u: o[-1]=(o[-1][0],x[1],o[-1][2]+x[2])     # one number, drawn left to right
        else: o.append(x)
    G[k]=o; W.append(k)
W=sorted(W)[part::parts]; o={}
for z in range(0,len(W),50):
    J=[]
    for k in W[z:z+50]:
        b,n,i=k.split(':'); im=Image.open(f'{NB}/l/{b}/{n}_{i}.png').convert('L'); w,h=im.size; x=w
        for q in sorted(G[k],reverse=True)+[None]:
            l=q[1] if q else 0; c=im.crop((l,0,max(l+1,x),h)); x=q[0] if q else 0
            if c.width<6 or sum(c.histogram()[:128])<8: J.append((k,None)); continue
            p=Image.new('L',(c.width+20,h),255); p.paste(c,(10,0)); J.append((k,p))
    Fi=[]
    for j,(k,im) in enumerate(J):
        if im is not None: p=f'{NB}/ros/r{part}_{j}.png'; im.resize((round(im.width*1.4),im.height),3).save(p); Fi.append((j,p))
    T=[read([p for _,p in Fi],m,f'rd{part}') for m in M]; D={j:[t[q] for t in T] for q,(j,_) in enumerate(Fi)}
    for _,p in Fi: os.remove(p)
    for j,(k,_) in enumerate(J): o.setdefault(k,[[x[2] for x in sorted(G[k],reverse=True)],[]])[1].append(D.get(j,['','','']))
    json.dump(o,open(f'{NB}/ros/rd{part}.json','w',encoding='utf8'),ensure_ascii=False)
print(part,len(o))
