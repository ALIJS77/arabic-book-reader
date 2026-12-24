# ev.py <tessdata dir> pages... : app-like OCR vs truth. CER + list of wrong words
import json,subprocess,sys,re,difflib,os,tempfile
from concurrent.futures import ThreadPoolExecutor
from PIL import Image
sys.stdout.reconfigure(encoding='utf-8')
T=r"C:\Program Files\Tesseract-OCR\tesseract.exe"
def norm(t):
    t=t.replace(',','،').replace(';','؛').replace('?','؟').replace('ـ','').replace('\u200e','').replace('\u200f','').replace('-','')
    t=re.sub(r'\s+([.،؛:!؟»])',r'\1',t)
    return re.sub(r'\s+',' ',t).strip()
def compose(n):
    L=json.load(open(f'g{n}s.json')); s=Image.open(f'g{n}s.png').convert('L'); u=L['unit']
    lines=[l for b in L['blocks'] if b['kind']=='paragraph' for l in b['lines']]
    g=round(.8*u); m=round(u); H=sum(l['sh']+g for l in lines)-g+2*m
    o=Image.new('L',(s.size[0]+2*m,H),255); y=m
    for l in lines: o.paste(s.crop((0,l['sy'],s.size[0],l['sy']+l['sh'])),(m,y)); y+=l['sh']+g
    f=f'_c{n}.png'; o.save(f); return f
def ocr(n,td,psm='6'):
    env=dict(os.environ,OMP_THREAD_LIMIT='1')
    return subprocess.run([T,compose(n),'-','-l','ara','--tessdata-dir',td,'--psm',psm],capture_output=True,env=env).stdout.decode('utf8')
def lev(a,b):
    p=list(range(len(b)+1))
    for i,x in enumerate(a,1):
        q=[i]
        for j,y in enumerate(b,1): q.append(min(p[j]+1,q[-1]+1,p[j-1]+(x!=y)))
        p=q
    return p[-1]
if __name__=='__main__':
    td=sys.argv[1]; ps=[int(x) for x in sys.argv[2:]]
    with ThreadPoolExecutor(4) as ex: outs=list(ex.map(lambda n:ocr(n,td),ps))
    for n,o in zip(ps,outs):
        g=norm(open(f'gt/{n}.txt',encoding='utf8').read()); o=norm(o)
        gw,ow=g.split(),o.split(); sm=difflib.SequenceMatcher(None,gw,ow,autojunk=False)
        bad=[(' '.join(gw[a:b]),' '.join(ow[c:d])) for t,a,b,c,d in sm.get_opcodes() if t!='equal']
        print(f'p{n} CER {100*lev(g,o)/len(g):.2f}% wrong words {sum(len(x[0].split()) for x in bad)}/{len(gw)}'); print('   ',' | '.join(f'{a} -> {b}' for a,b in bad))
