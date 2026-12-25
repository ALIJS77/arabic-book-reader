# unread cut-outs that lie under the box of a word read on the cut-out beside them
import sys,random; sys.path.insert(0,'tools3'); from nblib import *; sys.stdout.reconfigure(encoding='utf-8')
from concurrent.futures import ThreadPoolExecutor
from collections import Counter
random.seed(int(sys.argv[1])); J=[]
for b in BOOKS:
    ps=[p for p in pages(b) if p>15]; 
    for n in ([200] if b=='nah' else [])+random.sample(ps,14 if b=='nah' else 6):
        L=json.load(open(f'{NB}/{b}/{n}.json')); u=L['unit']; pad=max(6,round(.25*u))
        ls=[l for c in L['blocks'] if c['kind']=='paragraph' for l in c['lines']]
        for i,(l,im) in enumerate(zip(ls,crops(b,n))):
            if im is None: continue
            p=f'{NB}/l/_dup{b}{n}_{i}.png'; im.resize((round(im.width*1.4),im.height),3).save(p)
            J.append((b,n,i,l,u,min(w['x0'] for w in l['words'])-pad,p))
def go(k):
    Q=J[k::6]; f=f'{NB}/_dup{k}.txt'; open(f,'w',newline='\n').write('\n'.join(j[6] for j in Q)+'\n')
    o=subprocess.run([T,f,'-','-l','ara','--tessdata-dir',f'{TD}/H-15000','--psm','13','-c','tessedit_create_hocr=1'],capture_output=True,env=dict(os.environ,OMP_THREAD_LIMIT='1')).stdout.decode('utf8')
    return [(j,[(int(x),int(z),int(c),html.unescape(re.sub('<[^>]+>','',t))) for x,z,c,t in re.findall(r"<span class='ocrx_word'[^>]*?bbox (\d+) \d+ (\d+) \d+; x_wconf (\d+)[^>]*>(.*?)</span>",pg,re.S)]) for j,pg in zip(Q,re.split("<div class='ocr_page'",o)[1:])]
with ThreadPoolExecutor(6) as ex: A=[x for r in ex.map(go,range(6)) for x in r]
C=Counter(); out=[]
for (b,n,i,l,u,left,p),W in A:
    cl=[(w['x0'],w['x1']) for w in l['words']]; W=[(x/1.4+left,z/1.4+left,c,t) for x,z,c,t in W]; own={}
    for w in W:
        ov=[min(w[1],z)-max(w[0],a) for a,z in cl]; k=max(range(len(cl)),key=lambda q:ov[q])
        if ov[k]>0: own.setdefault(k,[]).append(w)
    C[b,'clips']+=len(cl)
    for k,(a,z) in enumerate(cl):
        if k in own: continue
        C[b,'unread']+=1
        best=max(((min(w[1],z)-max(w[0],a))/(z-a),q,w) for q in own for w in own[q]) if own else (0,0,(0,0,0,''))
        q=best[1]; gap=max(a-cl[q][1],cl[q][0]-z) if own else 99
        out.append((b,n,i,k,round(best[0],2),q-k,round(gap/u,2),round((z-a)/u,2),best[2][2],round((best[2][1]-best[2][0])/u,1),best[2][3]))
H=[]
for (b,n,i,l,u,left,p),W in A:
    cl=[(w['x0'],w['x1']) for w in l['words']]; own={}
    for x,z,c,t in W:
        w=(x/1.4+left,z/1.4+left,c,t); ov=[min(w[1],z)-max(w[0],a) for a,z in cl]; k=max(range(len(cl)),key=lambda q:ov[q])
        if ov[k]>0: own.setdefault(k,[]).append(w)
    for k,(a,z) in enumerate(cl):
        if k in own: continue
        for q in (k-1,k+1):
            if q not in own: continue
            for w in own[q]:
                gap=max(a-cl[q][1],cl[q][0]-z); f=e=q
                while f>0 and cl[f-1][0]-cl[f][1]<.3*u: f-=1
                while e+1<len(cl) and cl[e][0]-cl[e+1][1]<.3*u: e+=1
                un=cl[f][1]-cl[e][0]
                if re.search('[\u0621-\u064a]',w[3]) and gap<.3*u and min(w[1],z)-max(w[0],a)>.5*(z-a) and w[1]-w[0]<=un+.5*u: H.append((b,n,i,k,round(gap/u,2),round((z-a)/u,2),w[2],w[3]))
print('HIDDEN',len(H)); [print(*h) for h in H]
json.dump(H,open('nb/hid.json','w'))
sys.exit()
print(dict(C)); [print(*o) for o in sorted(out,key=lambda o:-o[4])]
