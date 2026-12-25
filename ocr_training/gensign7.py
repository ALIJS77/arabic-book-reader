# gensign.py part parts out : training files of the third data round. The honorific signs become one character each (same table as
# reader_app/lib/core/honorifics.dart), nah lines are labelled by the newer models, all else as in gennb.py
import sys,os; H0=os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0,H0)
part,parts,out=int(sys.argv[1]),int(sys.argv[2]),sys.argv[3]; dry='dry' in sys.argv; sys.argv=['x',str(part),str(parts),out,'huq,hik,tuh,sir,nah']
src=open(H0+'/gennb.py',encoding='utf8').read(); a=src.index("# plain lines the models"); b=src.index("if 'dry' in"); c=src.index("it=[]; bad=0"); S1,S2=src[a:b],src[c:]; exec(src[:a])
from collections import Counter as K
SIGN={'A':'©','M':'_','T':'+','S':'#','L':'>','R':'*'}; WORDS=r'صلى الله عليه وآله وسلم|صلى الله عليه وآله|عليهما السلام|عليهم السلام|عليها السلام|عليه السلام|رحمه الله'
key=lambda s:(lambda q:(q[0],int(q[1]),int(q[2])))(s.split(':'))
G={}
for f in ('gb','ga','gc'): # every line where a sign was seen, even weakly or of a kind left out
    for k,o in json.load(open(f'{NB}/{f}.json')).items(): G.setdefault(key(k),[]).extend(o)
def uniq(o):
    r=[]
    for q in sorted(o,key=lambda q:-q[3]):
        if all(q[1]-8<=p[0] or q[0]+8>=p[1] for p in r): r.append(q)
    return sorted(r,key=lambda q:-q[0])
G={k:uniq(o) for k,o in G.items()}
Q={}
for z in ('q','q2'):
    for f in glob.glob(f'{NB}/{z}_[0-9].json'): Q.update({key(k):v for k,v in json.load(open(f,encoding='utf8')).items()})
import difflib
def two(r):
    """the text two of the three agree on: the whole of it, or every single word"""
    w,n=K(r).most_common(1)[0]
    if n>=2: return w
    A,o=r[0].split(),[]; B=[x.split() for x in r[1:]]
    if any(len(x)!=len(A) for x in B): return None # same number of words, or the places are not sure
    for z in zip(A,*B):
        w,n=K(z).most_common(1)[0]
        if n<2: return None
        o.append(w)
    return ' '.join(o)
tidy=lambda t:re.sub(r'([(«\[])\s+',r'\1',re.sub(r'\s+([.،؛:!؟»)\]])',r'\1',re.sub(r'\s+',' ',t))).strip()
V=[]; st=K(); cnt={(k):(t,c) for k,t,c in U}
for k,(t,c) in cnt.items():
    if k in G: # hand-made and running-head labels: the words of the sign -> the sign
        s=[SIGN.get(q[2]) for q in G[k]]; m=re.findall(WORDS,t)
        if (k in H or '%s:%d:%d'%k in HD) and len(m)==len(s) and all(s) and not any('عليها' in x for x in m): it0=iter(s); V.append((k,re.sub(WORDS,lambda _:next(it0),t),c)); st['relabelled']+=1
        else: st['dropped']+=1
    elif k not in H and re.search(r'قال ثم|(الرسول|النبي|رسول الله) (ق|كل|قل)\S{0,3}(\s|$)|الرضي ث',re.sub(f'[{HAR}]','',t)): st['suspect']+=1
    else: V.append((k,t,c))
have={v[0] for v in V}
W0={'©':2,'#':2,'_':5,'+':5,'>':4,'*':8}; ns=K()
for k,o in G.items():
    if k in have or k not in Q or k[1] in TEST[k[0]] or any(q[3]<.64 or q[2] not in SIGN for q in o) or len(Q[k])!=len(o)+1: continue
    P=[two(r) for r in Q[k]]
    if None in P: st['pieces differ']+=1; continue
    if re.search('(فاطمة|الزهراء|الحسنين)\\s*$',re.sub(f'[{HAR}]','',P[0])) and k[0]=='huq': continue
    t=P[0]
    for q,x in zip(o,P[1:]): t+=f' {SIGN[q[2]]} '+x
    t=re.sub(r'\.\s*(?=[©_+#>*])','',tidy(t)); x=re.sub('[©_+#>*]','',t)
    if re.search('[A-Za-z|<=]',t) or len(re.findall('[\u0621-\u064a]',x))<3 or re.search(f'([{HAR}])\\1|(?<![\u0621-\u064a{HAR}])[{HAR}]',x) or x.count('(')!=x.count(')') or re.search('[\u0621-\u064a»«!][٠-٩0-9]|[٠-٩0-9][\u0621-\u064a»«!]',x): st['odd']+=1; continue
    S=set(re.findall('[©_+#>*]',t)); ns.update(S); V.append((k,t,max(W0[s] for s in S))); have.add(k); st['sign lines']+=1
for k,r in Q.items(): # nah lines the old models disagreed on, two of the new ones agree
    if k in have or k in G or k[1] in TEST[k[0]] or len(r)!=1: continue
    t=two(r[0])
    if t and good(t,k[0]) and not re.search('[©_+#<>*]| ثم:',t): V.append((k,t,2 if len(re.findall(f'[{HAR}]',t))>.5*len(re.findall('[\u0621-\u064a]',t)) else 1)); st['nah newly agreed']+=1
# labels of tuh and nah: only those whose harakat agree with the picture (mkfix.py)
FX={key(k):t for b0 in ('tuh','nah') for k,t in json.load(open(f'{NB}/fix_{b0}.json',encoding='utf8')).items()}
V2=[]; hv=set()
for k,t,c in V:
    if k[0] in ('tuh','nah') and k not in H and '%s:%d:%d'%k not in HD and not re.search('[©_+#>*]',t):
        if k not in FX: st['unproven']+=1; continue
        t=FX[k]; hv.add(k)
    V2.append((k,t,c))
for k,t in FX.items():
    if k in hv or k in H or k in G or '%s:%d:%d'%k in HD or k[1] in TEST[k[0]] or not good(t,k[0]): continue
    V2.append((k,t,1)); st['newly proven']+=1
BX=json.load(open(f'{NB}/brfix.json',encoding='utf8')); seenb={key(k) for k in BX['seen']}; BT={key(k):t for k,t in BX['text'].items()}
V2=[v for v in V2 if v[0] not in seenb or v[0] in H]; hb={v[0] for v in V2}
for k,t in BT.items():
    if k in hb or k in G or k[1] in TEST[k[0]] or (k not in FX and re.search('[\u0651\u064b-\u064d]',t)): continue
    V2.append((k,t,4)); st['bracket lines']+=1
V=[(k,t,(4 if re.search('\u0651[\u064b-\u0650]',t) else 2 if re.search('[\u0651\u064b-\u064d]',t) else 1) if k[0]=='tuh' and k in FX and k not in H and '[' not in t and ']' not in t else c) for k,t,c in V2]
U=V; exec(S1)
if part==0: print(st,ns,len(U),flush=True)
if dry:
    random.shuffle(V); [print(*k,t,c) for k,t,c in [v for v in V if re.search('[©_+#>*]',v[1])][:40]]; sys.exit()
random.seed(170+part); np.random.seed(170+part); exec(S2)
