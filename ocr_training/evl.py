# line-by-line OCR vs truth: evl.py <tessdata dir> <psm> pages...
import sys,os,subprocess,difflib; sys.path.insert(0,'../tools3')
from ev import norm,lev,T; from reallines import lines
from concurrent.futures import ThreadPoolExecutor
import unicodedata
td,psm=sys.argv[1:3]; tag=os.path.basename(td)
nf=lambda s:unicodedata.normalize('NFC',norm(s))
def f(a):
    n,im,t=a; p=f'_l_{tag}{os.environ.get('SX','1.4')}_{n}.png'; im=im.resize((round(im.size[0]*float(os.environ.get('SX','1.4'))),im.size[1]),3); im.save(p)
    o=subprocess.run([T,p,'-','-l','ara','--tessdata-dir',td,'--psm',psm],capture_output=True,env=dict(os.environ,OMP_THREAD_LIMIT='1')).stdout.decode('utf8'); return n,nf(o),t and nf(t)
for pg in sys.argv[3:]:
    with ThreadPoolExecutor(4) as ex: r=list(ex.map(f,lines(int(pg))))
    e=c=w=W=0; bad=[]
    for n,o,t in r:
        if t is None: continue
        e+=lev(t,o); c+=len(t); a,b=t.split(),o.split(); W+=len(a)
        for k,i,j,x,y in difflib.SequenceMatcher(None,a,b,autojunk=False).get_opcodes():
            if k!='equal': w+=max(j-i,1 if y>x else 0); bad.append(f"{' '.join(a[i:j])} -> {' '.join(b[x:y])}")
    print(f'p{pg} CER {100*e/c:.2f}% wrong words {w}/{W}'); print('   ',' | '.join(bad))
