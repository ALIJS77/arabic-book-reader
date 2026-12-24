import sys,os; os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','bk')); sys.path.insert(0,'../tools3')
from synth import *; from mklstmf import mk; from reallines import lines
part,parts=int(sys.argv[1]),int(sys.argv[2]); N=int(os.environ.get('N','4200')); SEED=int(os.environ.get('SEED','0')); random.seed(part+SEED); np.random.seed(part+SEED)
c=corpus(); ps=list(FONTS); w=list(FONTS.values()); it=[]
ok=set(open('../tr/chars.txt',encoding='utf8').read())|{' '}
while len(it)<N//parts:
    p=random.choices(ps,w)[0]; d,t=variant(random.choice(c),p)
    if set(t)-ok: continue
    im=render(d,p,round(random.uniform(36,50)/alef(p,1)))
    if im: it.append((f's{part}_{len(it):05d}',degrade(im),t))
rl=[x for n in list(range(5,13))+[14,18,22,26,34,42,50,70,80,90] for x in lines(n) if x[2]]
for k in range(10):
    if k%parts!=part: continue
    for n,im,t in rl:
        t=t.replace('ـ ','- ').replace('ـ','')
        assert not set(t)-ok,(n,set(t)-ok)
        it.append((f'{n}_a{k}',im if k==0 else degrade(im),t))
fs=mk([x for x in it],'../tr/'+os.environ.get('OUT','data'),marks_first=True)
open(f'../tr/{os.environ.get('OUT','data')}{part}.list','w',newline='\n').write('\n'.join(os.path.abspath(f) for f in fs)+'\n'); print(part,len(it),len(fs))
