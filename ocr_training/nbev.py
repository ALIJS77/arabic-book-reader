# nbev.py model [stretch]: test pages of the 5 new books. wrong words with harakat; and letters only
import sys; from nblib import *; sys.stdout.reconfigure(encoding='utf-8')
import re,difflib,unicodedata,tempfile
m=sys.argv[1]; s=float(sys.argv[2]) if len(sys.argv)>2 and sys.argv[2][0]!='-' else 1.4; V='-v' in sys.argv
SG={'©':'عليه السلام','_':'عليهما السلام','+':'عليهم السلام','#':'صلى الله عليه وآله وسلم','>':'صلى الله عليه وآله','<':'صلى الله عليه وآله','*':'رحمه الله'}
def nf(t):
    t=re.sub('[©_+#<>*]',lambda m:f' {SG[m[0]]} ',t)
    t=t.replace('“','"').replace('”','"').replace('ـ','').replace('-','').replace(',','،'); t=re.sub(r'\.{4,}','',t); t=re.sub(r'\s*"\s*','"',t)
    t=re.sub(r'\s+([.،؛:!؟»)])',r'\1',t); t=re.sub(r'([«(])\s+',r'\1',t); t=re.sub(r'\s*(\([٠-٩0-9]+\))\s*(?=\S)',r' \1 ',t); return unicodedata.normalize('NFC',re.sub(r'\s+',' ',t).strip())
ba=lambda t:re.sub('[\u064b-\u0652\u0670]','',t)
def diff(a,b):
    a,b=a.split(),b.split(); w=0; o=[]
    for k,i,j,x,y in difflib.SequenceMatcher(None,a,b,autojunk=False).get_opcodes():
        if k!='equal': w+=max(j-i,1 if y>x else 0); o.append(f"{' '.join(a[i:j])} -> {' '.join(b[x:y])}")
    return w,len(a),o
GT='gt2' if '-2' in sys.argv else 'gt3' if '-3' in sys.argv else 'gt'; T=[0]*3; J=[]
for f in sorted(os.listdir(f'{NB}/{GT}')):
    b,n=f[:-4].split('_'); g=open(f'{NB}/{GT}/{f}',encoding='utf8').read().split('\n'); g=g[:-1] if g[-1]=='' else g; c=crops(b,int(n)); g+=['']*(len(c)-len(g)) if GT!='gt' else []; assert len(c)==len(g),(f,len(c),len(g))
    for i,(im,t) in enumerate(zip(c,g)):
        if im is None or not t: continue
        p=f'{NB}/l/_{os.path.basename(m)}_{GT}{b}{n}_{i}.png'; im.resize((round(im.size[0]*s),im.size[1]),3).save(p); J.append((b,t,p))
R=read([j[2] for j in J],m,'ev'+GT+os.path.basename(m))
for b in dict.fromkeys(j[0] for j in J):
    w=W=l=0; E=[]
    for (bb,t,_),r in zip(J,R):
        if bb!=b: continue
        a,A,o=diff(nf(t),nf(r)); w+=a; W+=A; E+=o; l+=diff(ba(nf(t)),ba(nf(r)))[0]
    if W: print(f'{b}: wrong {w}/{W}; letters only {l}'); T[0]+=w; T[1]+=W; T[2]+=l
    if V: print('   ',' | '.join(E))
print(m,s,'TOTAL',T[0],'/',T[1],'letters',T[2])
for j in J: os.remove(j[2])
