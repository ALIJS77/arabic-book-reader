# mkfix.py book [show]: training labels put right by the marks seen in the picture. A line is kept only if all marks agree in number and order
import sys,os,glob,json,re,numpy as np; sys.path.insert(0,os.path.dirname(os.path.abspath(__file__))); from nblib import *; from collections import Counter; sys.stdout.reconfigure(encoding='utf-8')
b=sys.argv[1]
TAB={'tuh':([19,23,30,33,36,44,45,43,50],{},{'/':[1,2,3,4,7,12,20],'S':[6,10,11,18,31,37,39,40,41,45,46,47,49],'u':[23,26],'U':[13,16,24],'=':[27,36],'?':[17,52,54,56]}),
 'nah':([10,11,27,31,32,41,57,62,66,67,72,74,77,79],{'/':[2,3,4,7,20,22,26,36,38,46,53,70]},{'/':[23,24,29,30,39,41],'S':[7,10,13,16,18,20,34,36,37,43,46,47,49,65],'K':[3],'u':[8,9,11,12,14,15,17,21,22,26,27,28,31,33,35,40,42,48,54,55,57,67,69,80],'U':[59,70,74],'=':[0,19,45,51],'?':[61,71,73,78,81,83,86,87]})}
S0,T1,CL=TAB[b]
C1,C2=np.load(f'{NB}/mkc_{b}.npy'),np.load(f'{NB}/mkc2_{b}.npy'); D=lambda A,C:(A**2).sum(1)[:,None]-2*A@C.T+(C**2).sum(1); K2={k:c for c,l in CL.items() for k in l}; K1={k:c for c,l in T1.items() for k in l}
X=[];M=[]
for f in sorted(glob.glob(f'{NB}/mk_{b}[0-9]*.npz')): z=np.load(f); X.append(z['X']); M.append(z['M'])
X=np.concatenate(X).reshape(-1,1024).astype(np.float32)/255; M=np.concatenate(M); a=np.concatenate([D(X[i:i+20000],C1).argmin(1) for i in range(0,len(X),20000)]); I=np.flatnonzero(np.isin(a,S0)); a2=D(X[I],C2).argmin(1)
P={}
for i,k in zip(I,a2):
    if k in K2: n,l,x0,y0,x1,y1=M[i].tolist(); P.setdefault((n,l),[]).append((K2[k],(x0+x1)/2,y0,y1))
for i in np.flatnonzero(np.isin(a,list(K1))):
    n,l,x0,y0,x1,y1=M[i].tolist(); P.setdefault((n,l),[]).append((K1[int(a[i])],(x0+x1)/2,y0,y1))
seen={tuple(m) for m in M[:,:2].tolist()}
R={(r['n'],r['i']):r['r'] for f in glob.glob(f'{NB}/p_*.json') for r in json.load(open(f,encoding='utf8')) if r['b']==b}
U={}
def unit(n):
    if n not in U: U[n]=json.load(open(f'{NB}/{b}/{n}.json'))['unit']
    return U[n]
st=Counter(); out={}
SH,FA,DA,KA,FT,DT,KT='\u0651\u064e\u064f\u0650\u064b\u064c\u064d'
bare=lambda w:re.sub('[\u064b-\u0652\u0670]','',w); core=lambda w:re.sub('[^\u0621-\u064a]','',bare(w)); LEX=Counter(); LEN=Counter()
for w in re.findall('[\u0621-\u0652]+',open(NB+'/../corp/tash2.txt',encoding='utf8').read()):
    x=bare(w)
    if x[-1:]=='ا': LEN[x]+=1; LEX[x]+=FT in w
def add(key,t,p):
    """tanween left out: on the words the corpus writes with it, if that makes just as many as the picture has"""
    W=t.split(); m=sum(q[0]=='=' for q in p); h=sum(1 for w in W if FT in w or KT in w)
    c=[i for i,w in enumerate(W) if FT not in w and KT not in w and LEN[core(w)]>=3 and LEX[core(w)]>.8*LEN[core(w)] and re.search('ا[^\u0621-\u064a]*$',w)]
    if not c or h+len(c)!=m: return None
    for i in c: W[i]=re.sub('ا([^\u0621-\u064a]*)$','ا'+FT+r'\1',W[i])
    return ' '.join(W)
def fix(key,t):
    u=unit(key[0]); p=P.get(key,[]); 
    if any(q[0]=='?' for q in p): return None,'unclear'
    S=sorted([q for q in p if q[0] in 'SK'],key=lambda q:-q[1]); rest=[q for q in p if q[0] not in 'SK']; v=[]
    for s in S:
        if s[0]=='K': v.append(KA); continue
        near=[q for q in rest if abs(q[1]-s[1])<.33*u]
        up=[q for q in near if (q[2]+q[3])/2<(s[2]+s[3])/2 and s[2]-q[3]<.25*u]; dn=[q for q in near if (q[2]+q[3])/2>(s[2]+s[3])/2 and q[2]-s[3]<.12*u]
        if len(up)+len(dn)>1: return None,'crowded'
        if up: v.append({'/':FA,'u':DA,'U':'~','=':FT}[up[0][0]]); rest.remove(up[0])
        elif dn:
            if dn[0][0] not in '/=': return None,'below'
            v.append({'/':KA,'=':KT}[dn[0][0]]); rest.remove(dn[0])
        else: v.append('')
    t=re.sub(f'([{FA}{DA}{KA}{FT}{DT}{KT}]){SH}',SH+r'\1',t)
    if t.count(SH)!=len(S): return None,'shadda count'
    it=iter(v); t2=re.sub(f'{SH}([{FA}{DA}{KA}{FT}{DT}{KT}]?)',lambda m:SH+next(it),t)
    t2=re.sub('~(?=[\u0621-\u064a])',DA,t2)
    if '~' in t2: return None,'damma kind'
    q=re.sub(f'{SH}.?',lambda m:'' if len(m[0])==1 or m[0][1] in FA+DA+KA+FT+DT+KT else m[0][1],t2)
    n=Counter(x[0] for x in rest)
    if n['=']!=q.count(FT)+q.count(KT): return None,'tanween'
    if n['U']!=q.count(DT) or n['u']!=q.count(DA): 
        if n['U']+n['u']!=q.count(DT)+q.count(DA): return None,'damma'
        return None,'damma kind'
    e=n['/']-q.count(FA)-q.count(KA)
    if e and not (b=='tuh' and e==len(re.findall('إ(?!'+KA+')',q))): return None,'strokes'
    return t2,'changed' if t2!=t else 'same'
if __name__=='__main__':
    ch=[]
    TEST={'tuh':{228,312},'nah':{406,149,630}}[b]
    for z in ('q','q2'):
        for f in glob.glob(f'{NB}/{z}_[0-9].json'):
            for k,v in json.load(open(f,encoding='utf8')).items():
                bb,n,i=k.split(':')
                if bb==b and len(v)==1 and (int(n),int(i)) in R: R[int(n),int(i)]=R[int(n),int(i)]+v[0]
    for k,r in R.items():
        if k not in seen or k[0] in TEST: continue
        g=Counter(core(x) for x in r).most_common(1)[0]
        if g[1]<max(2,.5*len(r)): st['letters differ']+=1; continue
        c=[w for w,_ in Counter(x for x in r if core(x)==g[0]).most_common()]; t=None; w=c[0]; first=None
        for x in c:
            t,why=fix(k,x)
            if why=='tanween':
                t1=add(k,x,P.get(k,[]))
                if t1:
                    t,y=fix(k,t1)
                    if t: why='added'
            first=first or why
            if t:
                if x!=c[0]: why='other reading'
                break
        if not t: why=first
        st[why]+=1
        if t: out['%s:%d:%d'%(b,*k)]=t; 
        if why==(sys.argv[2] if len(sys.argv)>2 else 'changed'): ch.append((k,w,t))
    print(st,len(out)); json.dump(out,open(f'{NB}/fix_{b}.json','w',encoding='utf8'),ensure_ascii=False)
    import random; random.seed(4); random.shuffle(ch); o=Image.new('L',(1400,16*64),255)
    for j,(k,w,t) in enumerate(ch[:16]):
        A,B=w.split(),t.split(); print(k,' | '.join(f'{x} => {y}' for x,y in zip(A,B) if x!=y)); im=crops(b,k[0])[k[1]]; s=min(1,1400/im.width); im=im.resize((int(im.width*s),int(im.height*s))); o.paste(im.crop((0,max(0,im.height-64)//3,im.width,max(0,im.height-64)//3+64)),(0,j*64))
    o.save(f'{NB}/fix.png')
