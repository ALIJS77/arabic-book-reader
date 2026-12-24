# images+text -> .lstmf . mk(list of (name,PIL,text)), outdir, vis options
import os,subprocess,sys
from concurrent.futures import ThreadPoolExecutor
sys.path.insert(0,os.path.dirname(__file__))
from vis import vis
T=r"C:\Program Files\Tesseract-OCR\tesseract.exe"
TD=os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),'td','best')
def one(a):
    name,im,text,out,kw=a; b=os.path.join(out,name); im.save(b+'.png'); w,h=im.size
    open(b+'.box','w',encoding='utf8',newline='\n').write(f'WordStr 0 0 {w} {h} 0 #{vis(text,**kw)}\n\t {w} 0 {w+1} {h} 0\n')
    subprocess.run([T,b+'.png',b,'-l','ara','--tessdata-dir',TD,'--psm','13','lstm.train'],capture_output=True,env=dict(os.environ,OMP_THREAD_LIMIT='1'))
    return b+'.lstmf' if os.path.exists(b+'.lstmf') else None
def mk(items,out,**kw):
    os.makedirs(out,exist_ok=True)
    with ThreadPoolExecutor(int(os.environ.get("TH","6"))) as ex: return [x for x in ex.map(one,[(n,i,t,out,kw) for n,i,t in items]) if x]
