# mkfix_s.py book [show] : labels of a fully vowelled book proven by an independent vowelled text (web2/v2.txt, which leaves fathas out).
# A line is kept only if every word is the text's word, letter by letter and mark by mark. -> nb/fix_<book>.json
import sys,os,glob,json,re,difflib; sys.path.insert(0,os.path.dirname(os.path.abspath(__file__))); from nblib import *; from collections import Counter,defaultdict; sys.stdout.reconfigure(encoding='utf-8')
b=sys.argv[1]; H='\u064b-\u0652\u0670'; bare=lambda t:re.sub(f'[{H}ـ]','',t)
def fold(w): # letters only, spelled alike
    return re.sub('[أإآٱ]','ا',re.sub('[^\u0621-\u064a]','',bare(w))).replace('ى','ي')
T=[w for w in re.findall(f'[\u0621-\u064a{H}\u0671]+',open(NB+'/../web2/v2.txt',encoding='utf8').read()) if fold(w)]; F=[fold(w) for w in T]
G=defaultdict(list)
for i in range(len(F)-1): G[F[i],F[i+1]].append(i)
def units(w): # [(letter, marks)]
    return [(m[0],''.join(sorted(m[1:]))) for m in re.findall(f'[\u0621-\u064a\u0671][{H}]*',w.replace('ـ',''))]
def same(w,t,last=False):
    """does the reading w say what the text t says? fathas are not written in t"""
    A,B=units(w),units(t)
    if len(A)!=len(B): return False
    for i,((x,m),(y,n)) in enumerate(zip(A,B)):
        if x!=y and {x,y}-set('اأإآٱ') and {x,y}!={'ي','ى'}: return False
        if x!=y and i and {x,y}<=set('اأإآ'): return False
        n2=n.replace('\u0670',''); m2=m.replace('\u0670','')
        if m2==n2: # nothing written in the text: a fatha, or a letter that carries none
            if m2=='' and not (y in 'اىآويٱ' or (y=='ل' and i<3) or i==len(A)-1): return False # a mark was lost
            continue
        if m2.replace('\u064e','')==n2: continue          # the fatha the text leaves out
        if n2=='' and m2=='\u0652' and y in 'وي': continue
        if m2=='' and (y in 'اوي' and n2=='\u0652' or i==0 and y in 'اأإٱ'): continue
        return False
    return True
MK=re.compile(f'[{H}]')
def mend(c,t):
    """the word as printed: letters and marks of the text t, fathas and the way of writing from the readings c; None if not sure"""
    core=lambda w:(lambda m:m and (w[:m.start()],m[0],w[m.end():]))(re.search(f'[\u0621-\u064a\u0671][\u0621-\u0671]*',re.sub('ـ','',w)))
    C=[core(w) for w in c]; C=[x for x in C if x and not re.search('[٠-٩]',x[1])]
    if len(C)<2: return None
    # signs and numbers round the word: as two readings have them
    pre,n1=Counter(x[0] for x in C).most_common(1)[0]; post,n2=Counter(x[2] for x in C).most_common(1)[0]
    if n1<2 or n2<2: return None
    B=units(t); L=[y for y,_ in B]; W=[units(x[1]) for x in C]; W=[w for w in W if len(w)==len(B)]
    if len(W)<2: return None
    bw=''.join(L)
    if all(not m for w in W for _,m in w): # printed without vowels
        w=Counter(''.join(x for x,_ in w) for w in W).most_common(1)[0]
        return pre+w[0]+post if w[1]>=2 and fold(w[0])==fold(bw) else None
    diff=[i for i,y in enumerate(L) if Counter(re.sub('[أإآٱ]','ا',w[i][0]).replace('ى','ي') for w in W).most_common(1)[0][0]!=re.sub('[أإآٱ]','ا',y).replace('ى','ي')]
    if len(diff)>1 or (diff and len(L)<4): return None
    st['letters mended']+=bool(diff); god=re.search('لله$|^الله|لله',bw) is not None and len(bw)<=7
    o=[]; k=len(B)
    for i,(y,n) in enumerate(B):
        n=n.replace('\u0670',''); v=Counter(w[i][1] for w in W).most_common(1)[0]; r=v[0]; rl=Counter(w[i][0] for w in W).most_common(1)[0][0]
        if y in 'أإ' and rl=='ا' and i==0 and all(w[i][0]=='ا' for w in W): y='ا'
        if y=='ي' and i==k-1 and rl=='ى' or y=='ى' and rl=='ي' and i==k-1: y=rl
        if god and y in 'له' and i<k-1: o.append(y+(r if '\u0651' not in r and '\u0670' not in r else '')); continue
        pre_al=i+1<k and L[i+1] in 'اى' and '\u064b' in B[i+1][1]+n; al=i and y in 'اى' and '\u064b' in n+B[i-1][1]
        if pre_al or al: # tanween may stand on the alef or before it
            q=n.replace('\u064b',''); a0=i if pre_al else i-1
            on=[j for j in (a0,a0+1) if j<k and sum('\u064b' in w[j][1] for w in W)*2>len(W)]
            here=(i==on[0]) if on else ('\u064b' in n)
            if not on and '\u064b' not in n and i+1<k: pass
            o.append(y+q+('\u064b' if here else '')); continue
        if n and n!='\u0651': o.append(y+''.join(sorted(n,key=lambda z:z!='\u0651'))); continue
        if y in 'اآ': o.append(y); continue
        if y=='ى': o.append(y+('\u0670' if sum('\u0670' in w[i][1] for w in W)*2>len(W) else '')); continue
        fa=sum('\u064e' in w[i][1] for w in W)*2>len(W)
        if y=='ي' and i==k-1 and not n: o.append(y+('\u064e' if fa else '')); continue
        if y in 'أ' or n=='\u0651' or True:
            pm=B[i-1][1] if i else ''
            madd=not n and not fa and ((y=='و' and '\u064f' in pm) or (y=='ي' and '\u0650' in pm))
            art=(y=='ل' and i and L[i-1]=='ا' and i<=2 and i+1<k and '\u0651' in B[i+1][1])
            if madd or art: o.append(y); continue
            dag='\u0670' if any('\u0670' in w[i][1] for w in W) else ''
            f='' if dag else '\u064e'
            if y=='ذ' and bare(bw) in ('ذلك','وذلك','فذلك','كذلك','بذلك','لذلك','ذلكم'): dag,f='\u0670',''
            if y=='ه' and (L[i+1:i+2]==['ذ'] or L[i+1:i+3]==['ك','ذ']): dag,f='\u0670',''
            if i==k-1 and not any('\u064e' in w[i][1] for w in W): # a word may end unvowelled in the print
                if any(w[i][1] not in ('','\u064e','\u0651') for w in W): return None
                f='' if sum(w[i][1]=='' for w in W)*2>len(W) else f
            o.append(y+n+f+dag)
    return pre+''.join(o)+post
R=[r for f in glob.glob(f'{NB}/w[sv]_*.json') for r in json.load(open(f,encoding='utf8')) if r['b']==b]; st=Counter(); chg=Counter(); num=[]; out={}; bad=[]
for r in R:
    V=[t.split() for t in r['r']]; st['lines']+=1; best=None
    # where in the text: the place most word pairs of all readings point to
    P=Counter()
    for v in V:
        f=[fold(w) for w in v]; q=[(i,w) for i,w in enumerate(f) if w]
        for j in range(len(q)-1):
            for i in G.get((q[j][1],q[j+1][1]),())[:200]: P[i-j]+=1
    if not P: st['not found']+=1; continue
    at,_=P.most_common(1)[0]; near=sum(c for a,c in P.items() if abs(a-at)<=2)
    if near<4: st['not found']+=1; continue
    pv=max(range(len(V)),key=lambda k:sum(difflib.SequenceMatcher(None,V[k],v,autojunk=False).ratio() for v in V)); n=sum(1 for w in V[pv] if fold(w))
    lo=max(0,at-4); seg=F[lo:at+n+5]
    # every reading votes for the text's words in order: words of each reading set against the text
    M=[]
    for v in V:
        q=[(i,fold(w)) for i,w in enumerate(v) if fold(w)]; d={}
        for tag,i,e,x,y in difflib.SequenceMatcher(None,[w for _,w in q],seg,autojunk=False).get_opcodes():
            if tag=='equal' or (tag=='replace' and e-i==y-x): d.update({lo+x+k:(q[i+k][0],tag=='equal') for k in range(e-i)})
        M.append(d)
    pos=[p for d in M for p,(_,eq) in d.items() if eq]
    if not pos: continue
    s,e=min(pos),max(pos); line=[]; ok=True; why=''
    # the line starts and ends with the same text word in at least two readings
    if sum(1 for d in M if d.get(s,(0,0))[1])<2 or sum(1 for d in M if d.get(e,(0,0))[1])<2: st['edge']+=1; continue
    ends=[[i for i,w in enumerate(v) if fold(w)] for v in V]
    if not any(d.get(s,(-1,))[0]==q[0] for d,q in zip(M,ends)) or not any(d.get(e,(-1,))[0]==q[-1] for d,q in zip(M,ends)): st['edge']+=1; continue
    prev=[None]*3
    for p in range(s,e+1):
        c=[V[k][d[p][0]] for k,d in enumerate(M) if p in d]; g=[w for w in c if same(re.sub(r'\(.*?\)|[^\u0621-\u0671]','',w),T[p])]
        m=mend(c,T[p]) if len(c)>=2 else None
        if not m: ok=False; why=f'{T[p]} <- {" / ".join(c)}'; break
        if Counter(c).most_common(1)[0][0]!=m: chg[Counter(c).most_common(1)[0][0]+' => '+m]+=1
        line.append(m)
    if not ok: st['word unproven']+=1; bad.append((r['n'],r['i'],why)); continue
    t=' '.join(line)
    hm=lambda x:len(MK.findall(x))
    if max(hm(' '.join(v)) for v in V)<.88*hm(t): st['marks lost in the picture']+=1; continue
    if any(re.search('[٠-٩]',w) and not re.search('[\u0621-\u064a]',w) for v in V for w in v): st['number apart']+=1; continue
    nt=re.findall('[٠-٩]+',t)
    if any(len(x)!=4 and int(x)>99 or not all(x in y for y in r['r']) and int(x)>4400 for x in nt) or (len(nt)>1 and any(not 0<int(y)-int(x)<4 for x,y in zip(nt,nt[1:]))): st['number unsure']+=1; continue
    if nt: num.append((r['n'],r['i'],int(nt[0]),f'{b}:{r["n"]}:{r["i"]}'))
    if re.search(r'[A-Za-z|<>#©_*"\]\[]',t) or t.count('(')!=t.count(')'): st['odd']+=1; continue
    out[f'{b}:{r["n"]}:{r["i"]}']=t; st['proven']+=1
# notes are numbered through the book: a number that does not fit between its neighbours is misread
num.sort()
for i,x in enumerate(num):
    near=sorted(y[2] for y in num[max(0,i-3):i+4]); m=near[len(near)//2]
    if abs(x[2]-m)>40: out.pop(x[3],None); st['number unsure']+=1; st['proven']-=1
print(st); json.dump(out,open(f'{NB}/fix_{b}.json','w',encoding='utf8'),ensure_ascii=False)
if 'show' in sys.argv: print(sum(chg.values()),'words changed'); [print('  ',x,n) for x,n in __import__('random').Random(2).sample(list(chg.items()),min(70,len(chg)))]
if 'show' in sys.argv: [print(k,v) for k,v in list(out.items())[:12]]; [print(*x) for x in bad[:45]]
