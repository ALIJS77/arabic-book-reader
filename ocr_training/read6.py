# read6.py part parts : pages not trained on and not tested on, cut as the phone cuts them, read by five models -> nb/r6/r_<part>.json ; goes on where it stopped
import sys,json,random; sys.path.insert(0,__import__('os').path.dirname(__import__('os').path.abspath(__file__))); from nblib import *; import pdfium as P
part,parts=int(sys.argv[1]),int(sys.argv[2]); os.chdir(NB+'/..'); M=['L-16000','T-24000','U-24000','S-8000','R-16000']
PER=dict(nah=230,tuh=100,hik=60,sir=90,huq=60,first=50,sub2=60); D='ala jisr kshf lay mhs mjb mky mntq naf nhn'.split()
used={(r['b'],r['n']) for f in glob.glob('nb/w_?.json') for r in json.load(open(f,encoding='utf8'))}
test={tuple(os.path.basename(f)[:-4].split('_')) for f in glob.glob('nb/gt*/*.txt')}|{('first',str(n)) for n in (3,4,60,100,110,125)}
J=[]
for b in list(PER)+D:
    r=random.Random(b+'6'); c=[g for g in range(4,P.count(P.doc(b))+1) if (b,str(g)) not in test and (b,g) not in used]; J+=[(b,g) for g in r.sample(c,min(len(c),PER.get(b,35)))]
random.Random(6).shuffle(J); J=J[part::parts]; f=f'nb/r6/r_{part}.json'; R=json.load(open(f,encoding='utf8')) if os.path.exists(f) else []; done={(r['b'],r['n']) for r in R}
print(len(J),'pages',flush=True)
J=[j for j in J if j not in done]
for c in range(0,len(J),8):
    K=[];F=[]
    for b,g in J[c:c+8]:
        s0=f'nb/r6/_s{part}.png'; L=P.cut('new9',b,g,s0); S=Image.open(s0).convert('L'); u=L['unit']; k=0; under=0
        for x in L['blocks']:
            if x['kind']!='paragraph': under=1; continue
            for l in x['lines']:
                w=l['words']; k+=1
                if not w: continue
                o=l.get('size') or u; a=min(q['x0'] for q in w); z=max(q['x1'] for q in w); pad=max(4 if o<u else 6,round(.25*o)); up=max(l['baseline'],round(1.65*o)); dn=max(l['sh']-l['baseline'],round(.9*o))
                if z-a<3*u: continue
                im=Image.new('L',(z-a+2*pad,up+dn+2*pad),255); im.paste(S.crop((a,l['sy'],z,l['sy']+l['sh'])),(pad,pad+up-l['baseline'])); im.save(f'nb/r6/{b}_{g}_{k}.png')
                q=f'nb/r6/_{part}_{len(F)}.png'; im.resize((round(im.width*1.4),im.height),3).save(q); F.append(os.path.abspath(q)); K.append(dict(b=b,n=g,i=k,s=o/u,y=l['page_box'][1],h=under))
    if F:
        T=[read(F,m,f'r6{part}') for m in M]
        for j,d in enumerate(K): d['r']=[t[j] for t in T]
        R+=K; open(f+'.t','w',encoding='utf8').write(json.dumps(R,ensure_ascii=False)); os.replace(f+'.t',f)
    print(c+8,len(R),flush=True)
