# readnew.py part parts perbook model... : read a spread of pages of the new books (test pages left out) with several models -> nb/w_<part>.json ; goes on where it stopped
import sys,json; from nblib import *
part,parts,per=map(int,sys.argv[1:4]); M=sys.argv[4:]; NEW=['nhn','lay','naf','mhs','mky','mjb','kshf','subhi','ala','mntq','jisr']
TESTN={'nhn':130,'lay':200,'naf':301,'mhs':240,'mky':326,'mjb':206,'kshf':210,'subhi':429,'ala':200,'mntq':232,'jisr':150}; MORE={'subhi':2}
P=[]
for b in NEW:
    p=[n for n in pages(b) if n!=TESTN[b]]; k=min(len(p),per*MORE.get(b,1)); P+=[(b,p[j*len(p)//k]) for j in range(k)]
P.sort(key=lambda x:(x[1]*7919+hash(x[0].encode()[0]))%10007); P=P[part::parts]
f=f'{NB}/w_{part}.json'; R=json.load(open(f,encoding='utf8')) if os.path.exists(f) else []; done={(r['b'],r['n']) for r in R}; P=[p for p in P if p not in done]
for c in range(0,len(P),6):
    K=[]
    for b,n in P[c:c+6]:
        for i,im in enumerate(crops(b,n)):
            if im is None or im.size[0]<60: continue
            im.save(f'{NB}/l/{b}/{n}_{i}.png'); K.append((b,n,i,im))
    if not K: continue
    F=[]
    for b,n,i,im in K: p=f'{NB}/l/{b}/_{n}_{i}.png'; im.resize((round(im.size[0]*1.4),im.size[1]),3).save(p); F.append(p)
    T=[read(F,m,f'w{part}') for m in M]
    for p in F: os.remove(p)
    R+=[dict(b=b,n=n,i=i,r=[t[j] for t in T]) for j,(b,n,i,_) in enumerate(K)]
    open(f+'.t','w',encoding='utf8').write(json.dumps(R,ensure_ascii=False)); os.replace(f+'.t',f)
    print(part,c,'/',len(P),len(R),flush=True)
