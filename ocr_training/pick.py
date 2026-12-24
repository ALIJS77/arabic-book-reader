import json,os,sys,re; sys.argv=['x','u4k','v4k','0','1']; os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','bk'))
import subprocess; from concurrent.futures import ThreadPoolExecutor
T=r"C:\Program Files\Tesseract-OCR\tesseract.exe"
def rd(f): return subprocess.run([T,f,'-','-l','ara','--tessdata-dir','../td/v4k','--psm','13'],capture_output=True,env=dict(os.environ,OMP_THREAD_LIMIT='1')).stdout.decode('utf8').strip().replace('\n',' ')
R=json.load(open('ps_0.json',encoding='utf8'))+json.load(open('ps_1.json',encoding='utf8'))
bad=re.compile('كأفع|دماًلله|كنوها|الخدوعين|رجأل|الأبع|ملأكف|تبح |^٠|بانصال|الحواروين|عبّاتي|وانع |آخرية|مبمط|لكتّي')
dis=[r for r in R if r['a']!=r['b']]
def f(r): r['c']=rd(f"ps/{r['n']}_{r['i']}_b.png"); return r
with ThreadPoolExecutor(6) as ex: list(ex.map(f,dis))
out=[(r['n'],r['i'],r['a']) for r in R if r['a']==r['b'] and len(r['a'])>4]+[(r['n'],r['i'],r['c']) for r in dis if r['c'] in (r['a'],r['b']) and len(r['c'])>4]
out=[o for o in out if not bad.search(o[2]+' ')]
json.dump(out,open('picked.json','w',encoding='utf8'),ensure_ascii=False); json.dump(dis,open('dis.json','w',encoding='utf8'),ensure_ascii=False)
print(len(R),len(dis),len(out)); left=[r for r in dis if r['c'] not in (r['a'],r['b'])]; print(len(left))
for r in left[:25]: print(r['n'],r['i'],'|',r['a'],'|',r['b'],'|',r['c'])
