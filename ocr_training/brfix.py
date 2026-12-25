# the square brackets brk.py saw, put into the text by the place of the words
import sys,os; sys.path.insert(0,os.path.dirname(os.path.abspath(__file__))); from nblib import *; from collections import Counter; from concurrent.futures import ThreadPoolExecutor; sys.stdout.reconfigure(encoding='utf-8')
B={}
for f in glob.glob(f'{NB}/brk_*[0-9].json'): B.update(json.load(open(f)))
R={'%s:%d:%d'%(r['b'],r['n'],r['i']):r['r'] for f in glob.glob(f'{NB}/p_*.json') for r in json.load(open(f,encoding='utf8'))}
for f in glob.glob(f'{NB}/q_[0-9].json'):
    for k,v in json.load(open(f,encoding='utf8')).items():
        if k in R and len(v)==1: R[k]=R[k]+v[0]
FX={k:t for b in ('tuh','nah') for k,t in json.load(open(f'{NB}/fix_{b}.json',encoding='utf8')).items()}
J=[]
for k in B:
    if k not in R: continue
    b,n,i=k.split(':'); im=crops(b,int(n))[int(i)]; p=f'{NB}/l/_br{b}{n}_{i}.png'; im.resize((round(im.width*1.4),im.height),3).save(p); J.append((k,p))
def go(q):
    X=J[q::6]
    if not X: return []
    f=f'{NB}/_br{q}.txt'; open(f,'w',newline='\n').write('\n'.join(p for _,p in X)+'\n')
    o=subprocess.run([T,f,'-','-l','ara','--tessdata-dir',f'{TD}/J-30000','--psm','13','-c','tessedit_create_hocr=1'],capture_output=True,env=dict(os.environ,OMP_THREAD_LIMIT='1')).stdout.decode('utf8')
    return [(k,[((int(x)+int(z))/2.8,html.unescape(re.sub('<[^>]+>','',t))) for x,z,t in re.findall(r"<span class='ocrx_word'[^>]*?bbox (\d+) \d+ (\d+) [^>]*>(.*?)</span>",pg,re.S)]) for (k,_),pg in zip(X,re.split("<div class='ocr_page'",o)[1:])]
with ThreadPoolExecutor(6) as ex: A=[x for r in ex.map(go,range(6)) for x in r]
out={}; st=Counter()
for k,W in A:
    t=FX.get(k); 
    if not t:
        t,n=Counter(R[k]).most_common(1)[0]
        if n<2: st['no majority']+=1; continue
    w=t.split(); W=sorted(W,key=lambda q:-q[0]); 
    if len(W)!=len(w) or re.search(r'[\[\]|]',t): st['words differ']+=1; continue
    br=sorted(B[k],key=lambda q:-q[1]); s=''.join(q[0] for q in br)
    if re.search(r'\[\[|\]\]',s): st['odd']+=1; continue
    ok=True
    for c,x0,_,x1,_ in br:
        m=(x0+x1)/2; right=[j for j,q in enumerate(W) if q[0]>m]; left=[j for j,q in enumerate(W) if q[0]<m]
        if c=='[':
            if not left: ok=False; break
            w[left[0]]='['+w[left[0]]
        else:
            if not right: ok=False; break
            w[right[-1]]=re.sub(r'((?:\([٠-٩]+\))?[.،؛:!؟]*)$',r']\1',w[right[-1]],count=1)
    if ok: out[k]=' '.join(w); st['ok']+=1
json.dump({'seen':list(B),'text':out},open(f'{NB}/brfix.json','w',encoding='utf8'),ensure_ascii=False); print(st)
import random; random.seed(2); S=random.sample(list(out),min(14,len(out))); im=Image.new('L',(1400,60*14),255)
for j,k in enumerate(S): b,n,i=k.split(':'); c=crops(b,int(n))[int(i)]; c.thumbnail((1400,60)); im.paste(c,(0,j*60)); print(out[k])
im.save(f'{NB}/brk.png'); [os.remove(p) for _,p in J]
