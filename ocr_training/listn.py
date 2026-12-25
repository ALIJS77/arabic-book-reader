# listn.py: list files of round 2: new books (without lines whose glyph the text does not name) + hard lines + a share of the old ones
import json,glob,random,re,os
NB='nb'; O={}; [O.update(json.load(open(f))) for f in glob.glob(f'{NB}/gl_?.json')]
SG={1:'#',22:'#',4:'>',8:'+',13:'_',12:'_',6:'+'}; W={}
for (k,x0,x1,_,_),c in json.load(open(f'{NB}/glc.json')): W.setdefault(k,[]).append((x0,'' if c in(11,23) else SG.get(c,'©')))
rd=lambda q:[l.strip() for f in sorted(glob.glob(q)) for l in open(f) if l.strip()]
N=[]; drop=0; ex=[]
for p in rd('tr/datan9?.list'):
    m=re.match(r'([a-z]+)(\d+)_(\d+)_\d+$',os.path.basename(p)[:-6]); k=':'.join(m.groups())
    if k in O and m[1]!='mhs':
        t=open(p[:-6]+'.box',encoding='utf8').readline().split('#',1)[1]; have=''.join(re.findall('[©_+#>*]',t)); want=''.join(x[1] for x in sorted(W.get(k,[]),reverse=True))
        if len(W.get(k,[]))!=len(O[k]) or sorted(have)!=sorted(want): drop+=1; ex.append((k,have,want)); continue
    N.append(p)
H=rd('tr/datah?.list'); T=[l.strip() for l in open('tr/trainK.txt') if l.strip()]
print('new',len(N),'dropped',drop,ex[:6],'hard',len(H),'old',len(T))
for name,sd,share in (('N',1,15000),('O',2,15000)):
    r=random.Random(sd); L=N+H+r.sample(T,share); r.shuffle(L); open(f'tr/train{name}.txt','w',newline='\n').write('\n'.join(L)+'\n'); print(name,len(L))
