# listt.py: round 5: percentages, more of the vowelled lines, less of the plain ones that are known already
import re,random,json,collections
from concurrent.futures import ThreadPoolExecutor as TP
H=re.compile('[\u064b-\u0652\u0670]'); D=collections.defaultdict(set)
for n in 'RS':
    for l in open(f'tr/train{n}.txt'):
        if l.strip(): D[re.split(r'[\\/]',l.strip())[-2]].add(l.strip())
def har(p):
    s=open(p[:-6]+'.box',encoding='utf8').readline().split('#',1)[-1]; return p,len(H.findall(s))/max(1,len(s))
with TP(16) as ex: R=dict(ex.map(har,sorted(D['datan7']|D['datad']|D['datav'])))
V=[p for p,x in R.items() if x>.25]; V7=sorted(p for p in V if 'datan7' in p); VD=sorted(p for p in V if 'datad' in p)
PC=[l.strip() for i in range(4) for l in open(f'tr/datap{i}.list') if l.strip()]
print('vowelled',len(V7),len(VD),'percent',len(PC),{k:len(v) for k,v in D.items()})
for name,sd in (('T',9),('U',10)):
    r=random.Random(sd); s=lambda k,n:r.sample(sorted(D[k]),min(n,len(D[k])))
    X=PC+V7+VD+sorted(D['datad'])+sorted(D['datae'])*2+sorted(D['datav'])+s('datan7',7000)+s('datan9',5000)+s('datac',4000)+s('data8',1500)+s('datab',2300)+s('data6',400)+s('data5',200)
    r.shuffle(X); open(f'tr/train{name}.txt','w',newline='\n').write('\n'.join(X)+'\n'); print(name,len(X))
