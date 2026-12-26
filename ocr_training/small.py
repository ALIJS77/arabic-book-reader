# small.py dll step : small print lines of all books, read in a picture of the page's size and of their own; how far the three models agree
import sys,os,json,difflib,random; sys.path.insert(0,'tools3'); import pdfium as p; from nblib import read; from PIL import Image; from concurrent.futures import ThreadPoolExecutor
from collections import defaultdict,Counter
dll,st=sys.argv[1],int(sys.argv[2]); J=[]; N=Counter()
for b in 'hik tuh huq nah sir nhn lay naf mhs mky mjb kshf subhi ala mntq jisr'.split():
    for n in range(8 if b=='hik' else 13,p.count(p.doc(b))-3,3 if b=='hik' else st):
        L=p.cut(dll,b,n,'nw/_sm.png'); 
        if L['complex']: continue
        u=L['unit']; S=None
        for i,l in enumerate(l for c in L['blocks'] if c['kind']=='paragraph' for l in c['lines']):
            N[b,'all']+=1
            if l['size']>=u-.01 or not l['words']: continue
            N[b,'small']+=1; S=S or Image.open('nw/_sm.png').convert('L'); w=l['words']; a=min(q['x0'] for q in w); z=max(q['x1'] for q in w); r=S.crop((a,l['sy'],z,l['sy']+l['sh'])); f=[]
            for k,o in enumerate((u,l['size'])):
                pad=max(4 if o<u else 6,round(.25*o)); up=max(l['baseline'],round(1.65*o)); dn=max(l['sh']-l['baseline'],round(.9*o)); im=Image.new('L',(z-a+2*pad,up+dn+2*pad),255); im.paste(r,(pad,pad+up-l['baseline'])); q=os.path.abspath(f'nw/_q{len(J)}_{k}.png'); im.resize((round(im.width*1.4),im.height),3).save(q); f.append(q)
            J.append((b,n,i,l['size']/u,f))
print({b:(N[b,'small'],N[b,'all']) for b in {x[0] for x in N}})
random.seed(1); random.shuffle(J); J=J[:150]; M=('L-16000','Q-8000','R-16000')
with ThreadPoolExecutor(6) as ex: R=list(ex.map(lambda a:read([j[4][a[0]] for j in J],a[1],f'sm{a[0]}{a[1][0]}'),[(k,m) for k in (0,1) for m in M]))
D=[]
for i,j in enumerate(J):
    ag=lambda T:sum(difflib.SequenceMatcher(None,T[x],T[y],autojunk=False).ratio() for x,y in ((0,1),(0,2),(1,2)))/3
    A,B=[R[k][i] for k in range(3)],[R[k+3][i] for k in range(3)]; D.append((ag(B)-ag(A),ag(A),ag(B),j,A,B))
print('lines',len(D),'agree before %.4f after %.4f'%(sum(d[1] for d in D)/len(D),sum(d[2] for d in D)/len(D)),'identical',sum(d[1]==1 for d in D),sum(d[2]==1 for d in D))
g=defaultdict(list); [g[d[3][0]].append(d) for d in D]
for b,x in g.items(): print(b,len(x),'%.3f %.3f'%(sum(d[1] for d in x)/len(x),sum(d[2] for d in x)/len(x)))
D.sort(key=lambda d:d[0]); json.dump([(d[0],d[3][:4],d[3][4],d[4],d[5]) for d in D],open('nw/small.json','w',encoding='utf8'),ensure_ascii=False)
for d in D[:8]+D[-6:]: print('%.2f'%d[0],*d[3][:3],'%.2f'%d[3][3],'\n  ','\n   '.join(d[4]),'\n  >','\n  > '.join(d[5]))
