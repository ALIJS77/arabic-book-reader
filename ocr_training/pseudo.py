# read every line of the unseen-by-tests pages with two models on two different crops
import json,sys,os,subprocess; os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','bk'))
from PIL import Image; from concurrent.futures import ThreadPoolExecutor
T=r"C:\Program Files\Tesseract-OCR\tesseract.exe"; M1,M2,part,parts=sys.argv[1],sys.argv[2],int(sys.argv[3]),int(sys.argv[4])
TEST={3,4,60,100,110,125}; HAVE={5,6,7,8,9,10,11,12,14,18,22,26,34,42,50,70,80,90}
os.makedirs('ps',exist_ok=True)
def rd(f,m,psm='13'): return subprocess.run([T,f,'-','-l','ara','--tessdata-dir','../td/'+m,'--psm',psm],capture_output=True,env=dict(os.environ,OMP_THREAD_LIMIT='1')).stdout.decode('utf8').strip().replace('\n',' ')
def job(a):
    n,i,l,s,u=a; p=max(6,round(.25*u)); xs=[w['x0'] for w in l['words']]+[w['x1'] for w in l['words']]
    c=s.crop((min(xs),l['sy'],max(xs),l['sy']+l['sh'])); bl=l['baseline']; o=Image.new('L',(c.size[0]+2*p,c.size[1]+2*p),255); o.paste(c,(p,p)); f1=f'ps/{n}_{i}_a.png'; o.save(f1)
    up=max(bl,round(1.65*u)); dn=max(l['sh']-bl,round(.9*u)); o=Image.new('L',(c.size[0]+2*p,up+dn+2*p),255); o.paste(c,(p,p+up-bl)); f2=f'ps/{n}_{i}_b.png'; o.save(f2)
    return dict(n=n,i=i,a=rd(f1,M1),b=rd(f2,M2))
J=[]
for n in range(13,160):
    if n in TEST|HAVE or n%parts!=part or not os.path.exists(f'g{n}s.json'): continue
    L=json.load(open(f'g{n}s.json')); s=Image.open(f'g{n}s.png').convert('L')
    J+=[(n,i,l,s,L['unit']) for i,l in enumerate(l for b in L['blocks'] if b['kind']=='paragraph' for l in b['lines'])]
with ThreadPoolExecutor(3) as ex: R=list(ex.map(job,J))
json.dump(R,open(f'ps_{part}.json','w',encoding='utf8'),ensure_ascii=False); print(len(R),sum(r['a']==r['b'] for r in R))
