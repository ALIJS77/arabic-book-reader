# synthetic lines full of stacked letters and marks, as classes of dictionary words
import sys,os; os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','bk')); sys.path.insert(0,'../tools3')
from synth import *; from mklstmf import mk
part,parts=int(sys.argv[1]),int(sys.argv[2]); N=int(os.environ.get('N','3600')); random.seed(600+part); np.random.seed(600+part)
C=[[w for w in DICT if re.search(r,w)] for r in ('^[وف]?[تينب]م[^\u064b-\u0652]','^[وفأ]?له','[نفتبثقئ]ىٰ?$','[صضسشطظ]يء?$|يء$','[ينتبس]ما','^(ال|لل|وال|بال)م[جحخ]','^لك?[أن]|لكن','[بتنيثف]ي$','.چ|چ.|^چ|[پگژ]')]
C[-1]=C[-1] or 'چه چرا چون چند چشم هيچ پدر پسر پيش گل گفت دگر بزرگ ژرف'.split()
FONT={k:v for k,v in FONTS.items()}; FONT[W+'trado.ttf']=12
def word():
    w=random.choice(random.choice(C)); r=random.random
    if w.endswith('ى') and r()<.85: w+='ٰ'
    if r()<.35 and not re.search('[ً-ْ]',w):
        k=[i for i in range(1,len(w)) if w[i] in 'بتجدرسشصضطقفلمنوي' and w[i-1]!='ا']
        if k: k=random.choice(k); w=w[:k+1]+'ّ'+random.choice(['','','ِ','َ','ُ'])*(k+1<len(w))+w[k+1:]
    if r()<.25: w+=random.choice(['،','،',':',':','..','.','؛','؟'])
    return w
c=corpus(); ps=list(FONT); wt=list(FONT.values()); it=[]
ok=set(open('../tr/chars.txt',encoding='utf8').read())|{' '}
while len(it)<N//parts:
    p=random.choices(ps,wt)[0]; ws=random.choice(c).split(); ws=[word() if random.random()<.4 else w for w in ws]
    for i in range(len(ws)-1):
        if random.random()<.05: ws[i]=random.choice([x for x in DICT[:3000] if x.endswith('ا')] or ['كتابا'])+'ً،'
    d,t=variant(' '.join(ws),p)
    if set(t)-ok: continue
    im=render(d,p,round(random.uniform(36,50)/alef(p,1)))
    if not im: continue
    im=degrade(im); im=im.resize((round(im.size[0]*random.uniform(1.3,1.5)),im.size[1]),3)
    it.append((f'h{part}_{len(it):05d}',im,t))
fs=mk(it,'../tr/data6',marks_first=True)
open(f'../tr/data6{part}.list','w',newline='\n').write('\n'.join(os.path.abspath(f) for f in fs)+'\n'); print(part,[len(x) for x in C],len(it),len(fs),[t for _,_,t in it[:3]])
