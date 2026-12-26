# readv.py part parts : pages with verses, not trained or tested on: every line read by one model, the lines of verses then by four more -> nb/rv/v_<part>.json. A fifth of the pages (t=1) is kept for testing only
import sys,json,random,zlib; sys.path.insert(0,__import__('os').path.dirname(__import__('os').path.abspath(__file__))); from nblib import *; import pdfium as P; from verses import find
part,parts=int(sys.argv[1]),int(sys.argv[2]); os.chdir(NB+'/..'); M=['T-24000','L-16000','V-24000','U-24000','S-8000']; os.makedirs('nb/rv',exist_ok=True)
PER=dict(ala=400,tuh=400,mky=420,mhs=300,jisr=60,nah=150)
used={(r['b'],r['n']) for f in glob.glob('nb/w_?.json') for r in json.load(open(f,encoding='utf8'))}|{(r['b'],r['n']) for f in glob.glob('nb/r6/r_?.json') for r in json.load(open(f,encoding='utf8'))}
test={tuple(os.path.basename(f)[:-4].split('_')) for f in glob.glob('nb/gt*/*.txt')}
J=[]
for b in PER:
    r=random.Random(b+'v'); c=[g for g in range(4,P.count(P.doc(b))+1) if (b,str(g)) not in test and (b,g) not in used]; J+=[(b,g) for g in r.sample(c,min(len(c),PER[b]))]
random.Random(7).shuffle(J); J=J[part::parts]; f=f'nb/rv/v_{part}.json'; S0=json.load(open(f,encoding='utf8')) if os.path.exists(f) else dict(done=[],rows=[]); done={tuple(x) for x in S0['done']}
print(len(J),'pages',flush=True); J=[j for j in J if j not in done]
for c in range(0,len(J),8):
    K=[];F=[]
    for b,g in J[c:c+8]:
        s0=f'nb/rv/_s{part}.png'; L=P.cut('new10',b,g,s0); S=Image.open(s0).convert('L'); u=L['unit']; k=0
        for x in L['blocks']:
            if x['kind']!='paragraph': continue
            for l in x['lines']:
                w=l['words']; k+=1
                if not w: continue
                o=l.get('size') or u; a=min(q['x0'] for q in w); z=max(q['x1'] for q in w); pad=max(4 if o<u else 6,round(.25*o)); up=max(l['baseline'],round(1.65*o)); dn=max(l['sh']-l['baseline'],round(.9*o))
                im=Image.new('L',(z-a+2*pad,up+dn+2*pad),255); im.paste(S.crop((a,l['sy'],z,l['sy']+l['sh'])),(pad,pad+up-l['baseline']))
                q=os.path.abspath(f'nb/rv/_{part}_{len(F)}.png'); im.resize((round(im.width*1.4),im.height),3).save(q); F.append(q); K.append((dict(b=b,n=g,i=k,t=int(zlib.crc32(f'{b}{g}'.encode())%5==0)),im))
    T=read(F,M[0],f'rv{part}') if F else []
    keep=set()
    for p in {(d['b'],d['n']) for d,_ in K}:
        I=[j for j,(d,_) in enumerate(K) if (d['b'],d['n'])==p]; W=[(j,w) for j in I for w in T[j].split()]
        for v in find([w for _,w in W]): keep|={W[x][0] for x in range(v['first'],v['last']+1)}
        keep|={j for j in I if any(c in T[j] for c in '﴿﴾')}
    keep=sorted(keep)
    if keep:
        X=[T]+[None]*4
        for q,m in enumerate(M[1:],1): r=read([F[j] for j in keep],m,f'rv{part}'); X[q]=dict(zip(keep,r))
        for j in keep: d,im=K[j]; im.save(f"nb/rv/{d['b']}_{d['n']}_{d['i']}.png"); d['r']=[X[q][j] for q in range(5)]; S0['rows'].append(d)
    S0['done']+=[list(j) for j in J[c:c+8]]
    open(f+'.t','w',encoding='utf8').write(json.dumps(S0,ensure_ascii=False)); os.replace(f+'.t',f); print(c+8,len(S0['rows']),__import__('time').strftime('%T'),flush=True)
print('END',flush=True)
