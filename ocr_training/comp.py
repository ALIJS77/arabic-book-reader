# comp.py part parts out total [show]: lines put together from the books' own pictures: a proven line, cut at its word gaps, gets real verse brackets, small raised note numbers and numbers with a slash
import sys,os; H0=os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0,H0)
a=sys.argv[1:4]; TOT=int(sys.argv[4]); show='show' in sys.argv; sys.argv=['x']+a; src=open(H0+'/gennew.py',encoding='utf8').read(); exec(src[:src.index("if part==0: print({k:v")])
from PIL import ImageDraw; from marks import comps
HAR2=HAR; canon=lambda t:re.sub("([\u064b-\u0650\u0652])\u0651",lambda m:"\u0651"+m[1],t)
random.seed(900+part); np.random.seed(900+part)
def info(b,n,C={}):
    if (b,n) not in C:
        L=json.load(open(f'{NB}/{b}/{n}.json')); u=L['unit']; p=max(6,round(.25*u)); C[b,n]=(u,[None if not l['words'] else p+max(l['baseline'],round(1.65*u)) for c in L['blocks'] if c['kind']=='paragraph' for l in c['lines']])
    return C[b,n]
def pic(k):
    im=Image.open(f'{NB}/l/{k[0]}/{k[1]}_{k[2]}.png').convert('L'); u,B=info(k[0],k[1]); return im,u,B[k[2]]
# digits: from page numbers that fit the page order
AR='٠١٢٣٤٥٦٧٨٩'; NM=defaultdict(list)
for r in R:
    if len(set(r['r']))==1 and re.fullmatch('[٠-٩]{2,3}',r['r'][0]): NM[r['b']].append((int(''.join(str(AR.index(c)) for c in r['r'][0])),r))
DG=defaultdict(list)
for b,q in NM.items():
    m,c=Counter(v-r['n'] for v,r in q).most_common(1)[0]
    if c<5: continue
    for v,r in random.sample(q,min(60,len(q))):
        if v-r['n']!=m: continue
        im,u,bl=pic((b,r['n'],r['i'])); A=np.asarray(im)<128; g=sorted(x for x in comps(A) if x[4].sum()>.006*u*u)
        if len(g)==len(str(v)):
            bl=max(x[3] for x in g)   # the number stands on the line
            for d,x in zip(str(v),g): DG[b].append((int(d),x[4],x[3]-bl,u))
BR={'o':[],'c':[]}
for b in ('mky','mhs'):
    for f in glob.glob(f'{NB}/ros/{b}?.json'):
        q=[x for x in json.load(open(f)) if x[0]>.86 and x[2] not in (326,240)]
        for s,kd,n,i,x0,x1,w in random.sample(q,min(70,len(q))): BR[kd].append((b,n,i,x0,x1))
def brk(kd,b):
    q=[x for x in BR[kd] if x[0]==b] or BR[kd]; x=random.choice(q); p=f'{NB}/l/{x[0]}/{x[1]}_{x[2]}.png'
    im=Image.open(p).convert('L') if os.path.exists(p) else crops(x[0],x[1])[x[2]]; u,B=info(x[0],x[1]); return im.crop((x[3],0,x[4],im.height)),u,B[x[2]]
def words(im,n,u):
    c=(np.asarray(im)<128).any(0); d=np.diff(np.concatenate(([0],c.view(np.int8),[0]))); s=np.flatnonzero(d==1); e=np.flatnonzero(d==-1)
    if n<2 or len(s)<n: return None
    g=sorted(((s[j+1]-e[j],j) for j in range(len(s)-1)),reverse=True); lo=g[n-2][0]; hi=g[n-1][0] if len(g)>=n else 0
    if lo<.13*u or lo<1.45*max(hi,1): return None
    cut=sorted(j for _,j in g[:n-1]); X=[]; a=0
    for j in cut+[len(s)-1]: X.append((int(s[a]),int(e[j]))); a=j+1
    return X[::-1],[int(s[j+1]-e[j]) for j in cut][::-1]   # right to left
def num(ds,b,u,scale,rise):
    """tile of a number: (picture, baseline)"""
    q=DG.get(b) or DG[random.choice(list(DG))]; T=[]
    if len({x[0] for x in q})<10: q=DG[max(DG,key=lambda z:len({x[0] for x in DG[z]}))]
    for d in ds:
        if d=='/': 
            h=round(1.15*u*scale); w=round(random.uniform(.32,.6)*u*scale); m=Image.new('L',(w+4,h),255); ImageDraw.Draw(m).line((2,h,w+2,0),fill=0,width=max(2,round(.09*u*scale))); T.append((m,round(.12*u*scale))); continue
        c=[x for x in q if x[0]==int(d)]
        if not c: return None
        _,m,dy,uu=random.choice(c); f=scale*u/uu; T.append((Image.fromarray(np.where(m,0,255).astype(np.uint8)).resize((max(1,round(m.shape[1]*f)),max(1,round(m.shape[0]*f))),3),round(dy*f)))
    sp=max(1,round(.1*u*scale)); W=sum(t.width+sp for t,_ in T); H=round(3*u); o=Image.new('L',(W,H),255); x=0; bl=round(2*u)
    for t,dy in T: o.paste(t,(x,bl+dy-t.height-round(rise*u))); x+=t.width+sp
    return o,bl
it=[]; ex=0; src1=[v for v in V if v[2]==1 and v[0][0] not in ('ala',) and 4<=len(v[1].split())<=16]; j=0
while len(it)<TOT//parts and j<TOT*6:
    j+=1; k,t,_=random.choice(src1); ws=canon(t).replace('ـ','').split()
    if set(t)-ok or re.search('[©_+#>*«»]',t): continue
    im,u,bl=pic(k); s=words(im,len(ws),u)
    if not s: st['cut unsure']+=1; continue
    X,G=s; plain=[not re.search(r'[()\[\]٠-٩]',w) for w in ws]; end=[re.search(r'[.،؛:!؟]$',w) is None for w in ws]; n=len(ws)
    T=[(im.crop((x0,0,x1,im.height)),bl,w,G[q-1] if q else 0) for q,((x0,x1),w) in enumerate(zip(X,ws))]; gm=max(3,int(np.median(G))); gap=lambda:max(2,round(gm*random.uniform(.6,1.3))); op=random.random(); INS=[]  # (position before word, tile, baseline, text, gap before, glue)
    b=k[0]
    if op<.55:
        q=[z for z in range(n) if plain[z]]
        if len(q)<2: continue
        i=random.choice(q); e=i+random.randint(1,8); e=min(e,n)
        while e>i+1 and not (end[e-1] and plain[e-1]): e-=1
        if not end[e-1] or not all(plain[i:e]): continue
        z=random.random(); first=z<.85; last=z>.15
        if not last: e=n
        if not first: i=0
        f=lambda kd:(lambda c,uu,B:(c.resize((max(1,round(c.width*u/uu)),max(1,round(c.height*u/uu))),3),round(B*u/uu)))(*brk(kd,b))
        if first: c,B=f('o'); INS.append((i,c,B,'﴿',gap(),False))
        if last:
            c,B=f('c'); INS.append((e,c,B,'﴾',max(1,round(.08*u)),True))
            if random.random()<.45:
                r=num(str(random.choice([random.randint(1,9),random.randint(1,30)])),b,u,random.uniform(.5,.68),random.uniform(.42,.8))
                if r: INS.append((e,*r,None,gap(),False)); INS[-1]=INS[-1]
        kind='bracket'
    elif op<.75:
        q=[z for z in range(1,n) if plain[z-1] and end[z-1]]
        if not q: continue
        e=random.choice(q); v=str(random.choice([random.randint(1,9),random.randint(1,40)])); r=num(v,b,u,random.uniform(.5,.68),random.uniform(.42,.8))
        if not r: continue
        INS.append((e,*r,''.join(AR[int(c)] for c in v),gap(),False)); kind='raised'
    else:
        q=[z for z in range(1,n+1) if plain[z-1] and (z==n or plain[z])]; q=[z for z in q if not end[z-1]] or q
        if not q: continue
        e=random.choice(q); v=f'{random.randint(1,120)}/{random.randint(1,480)}'; r=num(v,b,u,random.uniform(.8,1),random.uniform(-.1,.06))
        if not r: continue
        INS.append((e,*r,''.join(AR[int(c)] if c!='/' else c for c in v),gap(),False)); kind='slash'
    # a raised number after a bracket: its digits
    if kind=='bracket' and INS[-1][3] is None:
        v=str(random.choice([random.randint(1,9),random.randint(1,30)])); r=num(v,b,u,random.uniform(.5,.68),random.uniform(.42,.8))
        if not r: continue
        INS[-1]=(INS[-1][0],*r,''.join(AR[int(c)] for c in v),gap(),False)
    S=[]
    for q in range(n+1):
        for x in INS:
            if x[0]==q: S.append((x[1],x[2],x[3],x[4],x[5]))
        if q<n: c,B,w,g=T[q]; S.append((c,B,w,g,False))
    txt=''; W=20; up=max(x[1] for x in S); dn=max(x[0].height-x[1] for x in S); P=[]
    for q,(c,B,w,g,gl) in enumerate(S):
        after=q and S[q-1][2]=='﴿'; g=max(1,round(.08*u)) if after else g
        txt+=('' if q==0 or gl or after else ' ')+w; W+=(g if q else 0)+c.width; P.append(g if q else 0)
    o=Image.new('L',(W,up+dn),255); x=W-10
    for (c,B,w,g,gl),g in zip(S,P): x-=g+c.width; o.paste(c,(x,up-B))
    p0=max(6,round(.25*u)); top=max(0,up-(p0+round(1.65*u))); bot=min(o.height,up+round(.9*u)+p0); o=o.crop((0,top,W,bot))
    st[kind]+=1; z=o if random.random()<.55 else degrade(o) if 'degrade' in globals() else o; s=random.uniform(1.33,1.47); it.append((f'{b}{k[1]}_{k[2]}_{part}{len(it)}',z,txt,s))
    if len(it)==1 and not show:
        sys.path.insert(0,H0); os.chdir(NB+'/../bk'); from synth import degrade; from mklstmf import mk; from synthv import canon as _c
if show:
    print(dict(st),{b:(len(x),len({y[0] for y in x})) for b,x in DG.items()}); I=[x[1] for x in it[:22]]; o=Image.new('L',(max(i.width for i in I),sum(i.height+8 for i in I)),180); y=0
    for i in I: o.paste(i,(0,y)); y+=i.height+8
    o.thumbnail((1500,2000)); o.save(NB+'/../v3.png'); [print(x[2]) for x in it[:22]]; sys.exit()
fs=mk([(a,x.resize((round(x.width*s),x.height),3),t) for a,x,t,s in it],'../tr/'+a[2],marks_first=True); open(f'../tr/{a[2]}{part}.list','w',newline='\n').write('\n'.join(os.path.abspath(f) for f in fs)+'\n'); print(part,{str(k):v for k,v in st.items() if k in('bracket','raised','slash','cut unsure')},len(fs))
