# genhard.py part parts out [dry] : training files of the vowelled book (labels proven by the text, mkfix_s.py) and of the verse brackets (rosread.py)
import sys,os; H0=os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0,H0)
dry='dry' in sys.argv; a=sys.argv[1:4]; sys.argv=['x',a[0],a[1],a[2]]; src=open(H0+'/gennew.py',encoding='utf8').read(); D0=dry; exec(src[:src.index("U=defaultdict(list); st=Counter()")]); dry=D0
def lv(z):
    """three readings of a word that differ only in marks: each letter's marks as two have them"""
    U=[re.findall(f'[^{HAR}][{HAR}]*',w) for w in z]
    if len({''.join(x[0] for x in u) for u in U})!=1: return None
    o=''
    for t in zip(*U):
        w,n=Counter(t).most_common(1)[0]
        if n<2: return None
        o+=w
    return o
def vote(r):
    A,B,C=[x.split() for x in r]; o=[]
    if not len(A)==len(B)==len(C): return None
    for z in zip(A,B,C):
        w,n=Counter(z).most_common(1)[0]; w=w if n>=2 else lv(z)
        if not w: return None
        o.append(w)
    return ' '.join(o)
from qmatch import verse
V=[]; st=Counter(); BAD=[]
for k,t in json.load(open(f'{NB}/fix_sub3.json',encoding='utf8')).items():
    b,n,i=k.split(':')
    if int(n)!=429 and not re.search('لِلَ[تثدذرزسشصضطظلن]ّ|صَلَىٰ',t): V.append(((b,int(n),int(i)),t,3))
st['vowelled']=len(V)
for f in glob.glob(f'{NB}/ros/read3?.json'):
    for k,(g,P) in json.load(open(f,encoding='utf8')).items():
        t=''; good=True
        for j,r in enumerate(P):
            if any(r):
                q=list(r); w,n=Counter(q).most_common(1)[0]; w=w if n>=2 else vote(q)
                inside=(j>0 and g[j-1]=='o') or (j<len(g) and g[j]=='c')
                if inside:
                    w=verse(q)
                    if not w: BAD.append(q[0])
                if not w: good=False; break
                t+=' '+w
            if j<len(g): t+=' ﴿' if g[j]=='o' else '﴾'
        if not good: st['pieces differ']+=1; continue
        t=re.sub('﴿ ','﴿',t.strip()); t=re.sub(r'﴾\s*([.،؛:])',r'﴾\1',t); t=re.sub(r'﴾(?=[^\s.،؛:])','﴾ ',t)
        if not fine(re.sub('[﴿﴾]','',t),1) or re.search('﴿[^﴾]*﴿|﴾[^﴿]*﴾|﴿ ?﴾',t): st['odd']+=1; continue
        b,n,i=k.split(':'); V.append(((b,int(n),int(i)),t,4)); st['brackets',b]+=1
# lines with honorific glyphs (glread.py): the sign is known from its shape, the words between by vote
GL={}; [GL.update(json.load(open(f))) for f in glob.glob(f'{NB}/gl_?.json')]
V=[v for v in V if v[0][0]=='sub3' or '%s:%d:%d'%v[0] not in GL or v[0][0]=='mhs']     # a bracket line whose glyph the text does not name
SG={1:'#',22:'#',4:'>',8:'+',13:'_',12:'_',6:'6'}; GC=defaultdict(list)
for (k,x0,x1,_,_),c in json.load(open(f'{NB}/glc.json')): GC[k].append((x0,SG.get(c,'©')))
PL='(ا?لأئمة|الائمة|أئمتنا|بهم|أنهم|إنهم|عنهم|لهم|منهم|البيت|آل محمد|الأنبياء|المعصومين|الطاهرين|آبائه|أجداده|فإنهم)$'
for f in glob.glob(f'{NB}/ros/gz?.json'):
    for k,(g,P) in json.load(open(f,encoding='utf8')).items():
        b,n,i=k.split(':'); t=''; why=''; g=[x[1] for x in sorted(GC[k],reverse=True)]
        for j,r in enumerate(P):
            w=''
            if any(r):
                q=list(r); w,c=Counter(q).most_common(1)[0]; w=w if c>=2 else vote(q)
                if not w: why='words differ'; break
                if re.search('[©_+#>*]',w): why='sign inside'; break
            t+=' '+w
            if j<len(g):
                x=g[j]; pl=re.search(PL,re.sub('[.،؛:!؟»)]*$','',bare(t).strip()))
                if x=='6':
                    if not pl: why='plural unsure'; break
                    x='+'
                elif x=='©' and pl: why='single unsure'; break
                t+=' '+x
        if why: st['glyph',why]+=1; continue
        t=re.sub(r'([©_+#>]) ([).،؛:!؟»\]])',r'\1\2',re.sub(' +',' ',t.strip())); z=re.sub(' ?[©_+#>]','',t)
        if not fine(z,1) or not known(z,1) or z.count('(')!=z.count(')') or re.match('[©_+#>]',t): st['glyph','odd']+=1; continue
        V.append(((b,int(n),int(i)),t,3 if b=='mky' else 2)); st['glyph',b]+=1
# lines the first three models disagreed on: word by word, two of the two new ones and the best old one
RB=set()
for b in ('mky','mhs'):
    for f in glob.glob(f'{NB}/ros/{b}?.json'): RB|={f'{b}:{x[2]}:{x[3]}' for x in json.load(open(f)) if x[0]>.6}
for f in glob.glob(f'{NB}/wh_?.json'):
    for r in json.load(open(f,encoding='utf8')):
        k=(r['b'],r['n'],r['i']); ks='%s:%d:%d'%k
        if ks in GL and r['b']!='mhs' or ks in RB: st['wh','other']+=1; continue
        q=[r['r'][0],r['r'][1],order(r['q'][0])]; w,c=Counter(q).most_common(1)[0]; w=w if c==3 else vote(q)
        if not w: st['wh','no']+=1; continue
        if q[0]!=q[1] and q[0].replace(' ','')!=q[1].replace(' ',''): st['wh','new differ']+=1; continue
        if not fine(w,2) or not known(w,3) or r['b']=='ala' or re.search(r'[©_+#>*]',w): st['wh','odd']+=1; continue
        if r['b']=='mhs' and re.search(r'(?<!^)(?<![(\[٠-٩])[٠-٩]',re.sub(r'^\[[٠-٩]+\] [٠-٩]+-','',w)): st['wh','raised?']+=1; continue
        V.append((k,w,1)); st['wh',r['b']]+=1
if part==0: print(dict(st),len(V),flush=True)
if dry:
    random.seed(1); print('NOT PROVEN',*random.sample(BAD,25),sep='\n  ')
    random.seed(3); [print(*k,'|',t) for k,t,c in random.sample([v for v in V if v[2]==1],45)]; sys.exit()
"""the rest as in gennew.py"""
exec(src[src.index("os.chdir(NB+'/../bk')"):].replace("im=Image.open(f'{NB}/l/{k[0]}/{k[1]}_{k[2]}.png').convert('L')","q=f'{NB}/l/{k[0]}/{k[1]}_{k[2]}.png'; im=Image.open(q).convert('L') if os.path.exists(q) else crops(k[0],k[1])[k[2]]"))
