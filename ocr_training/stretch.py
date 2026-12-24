# train4.txt lines, widened: Arabic stacks letters, the net needs more steps across
import os,sys,random,subprocess
from PIL import Image; from concurrent.futures import ThreadPoolExecutor
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','tr')); sys.path.insert(0,'../tools3')
from mklstmf import T,TD
random.seed(5); out='data5'; os.makedirs(out,exist_ok=True)
L=[(l.strip()[:-6],random.uniform(1.3,1.5)) for l in open('train4.txt') if l.strip()]
def f(a):
    b,s=a; o=os.path.join(out,os.path.basename(b)); im=Image.open(b+'.png').convert('L'); w,h=im.size; W=round(w*s)
    im.resize((W,h),3).save(o+'.png')
    t=open(b+'.box',encoding='utf8').read().split('#',1)[1].split('\n')[0]
    open(o+'.box','w',encoding='utf8',newline='\n').write(f'WordStr 0 0 {W} {h} 0 #{t}\n\t {W} 0 {W+1} {h} 0\n')
    subprocess.run([T,o+'.png',o,'-l','ara','--tessdata-dir',TD,'--psm','13','lstm.train'],capture_output=True,env=dict(os.environ,OMP_THREAD_LIMIT='1'))
    return os.path.abspath(o+'.lstmf') if os.path.exists(o+'.lstmf') else None
with ThreadPoolExecutor(8) as ex: r=[x for x in ex.map(f,L) if x]
open('train5.txt','w',newline='\n').write('\n'.join(r)+'\n'); print(len(L),len(r))
