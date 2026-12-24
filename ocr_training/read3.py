# three newer models read every line of the book (not the test pages): r3_<part>.json
import sys,os,json,subprocess; os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','bk')); sys.path.insert(0,'../tools3')
from PIL import Image; from concurrent.futures import ThreadPoolExecutor
from reallines import lines; import reallines
T=r"C:\Program Files\Tesseract-OCR\tesseract.exe"; os.makedirs('r3',exist_ok=True)
part,parts=int(sys.argv[1]),int(sys.argv[2]); M=[('x2',1.4),('y1',1.5),('w3',1.45)]
def rd(f,td): return subprocess.run([T,f,'-','-l','ara','--tessdata-dir','../td/'+td,'--psm','13'],capture_output=True,env=dict(os.environ,OMP_THREAD_LIMIT='1')).stdout.decode('utf8').strip().replace('\n',' ')
def al(n):
    L=json.load(open(f'g{n}s.json')); k=sum(len(b['lines']) for b in L['blocks'] if b['kind']=='paragraph')
    p=f'gt/{n}.txt'; real=os.path.exists(p); o=reallines.open if hasattr(reallines,'open') else open
    if not real:
        import io; reallines.open=lambda f,**kw: io.StringIO('\n'.join(['x']*k)) if f==p else open(f,**kw)
    r=[(im,t) for _,im,t in lines(n)]
    if not real: del reallines.open
    return real,r
R=[]
for n in range(1,161):
    if n%parts!=part or n in {3,4,60,100,110,125}: continue
    try: real,L=al(n)
    except FileNotFoundError: continue
    if real: continue
    for i,(im,_) in enumerate(L): im.save(f'r3/{n}_{i}.png'); R.append({'n':n,'i':i,'im':im})
def f(r):
    im=r.pop('im'); r['r']=[]
    for td,s in M:
        p=f"r3/_{r['n']}_{r['i']}_{td}.png"; im.resize((round(im.size[0]*s),im.size[1]),3).save(p); r['r'].append(rd(p,td)); os.remove(p)
    return r
with ThreadPoolExecutor(2) as ex: R=list(ex.map(f,R))
json.dump(R,open(f'r3_{part}.json','w',encoding='utf8'),ensure_ascii=False)
from collections import Counter; print(part,len(R),Counter(len(set(r['r'])) for r in R))
