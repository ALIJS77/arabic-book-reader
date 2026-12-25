# heads.py : labels of running heads and page numbers (printed number = page of the file) -> nb/heads.json {b:n:i text}
import sys,os,json,glob,re,difflib; sys.path.insert(0,os.path.dirname(os.path.abspath(__file__))); from nblib import *
AR=str.maketrans('0123456789','٠١٢٣٤٥٦٧٨٩'); ar=lambda n:str(n).translate(AR)
TEST={'hik':{36},'tuh':{228,312},'huq':{234},'nah':{406,149,630},'sir':{82}}
A='عليه السلام'; P='صلى الله عليه وآله وسلم'; NT={}
for l in open(NB+'/heads.txt',encoding='utf8'):
    k,t=l.strip().split(' ',1); a,_,z=k.partition('-')
    for n in range(int(a),int(z or a)+1,2): NT[n]=t.replace('@',A).replace('#',P)
HU=[(int(a),int(z),c) for a,z,c in (re.match(r'(\d+)-(\d+) (.*)',l).groups() for l in open(NB+'/heads_huq.txt',encoding='utf8'))]
ORD='الأول الثاني الثالث الرابع الخامس السادس السابع الثامن التاسع العاشر'.split()
R={}
for f in sorted(glob.glob(f'{NB}/p_*.json')):
    for r in json.load(open(f,encoding='utf8')): R.setdefault((r['b'],r['n']),{})[r['i']]=r['r']
le=lambda t:re.sub('[^\u0621-\u064a]','',t); sim=lambda a,b:difflib.SequenceMatcher(None,le(a),le(b)).ratio()
DOT='....'; H={}; miss=[]
for (b,n),L in sorted(R.items()):
    if n in TEST[b]: continue
    first,last=min(L),max(L); t=L[first][0] if first==0 else ''; x=None
    if b=='tuh' and len(L)>5:
        if not le(L[last][0]) and len(L[last][0])<=6: H[f'{b}:{n}:{last}']=ar(n)
        continue
    if b=='nah':
        x=f'{ar(n)} نهج البلاغة' if n%2==0 else f'{NT[n]} {ar(n)}' if n in NT else None
    elif b=='huq':
        c=next((c for a,z,c in HU if a<=n<=z),None); x=f'{ar(n)}{DOT} «نظام حقوق المرأة في الإسلام»' if n%2==0 and n>27 else f'«{c}»{DOT} {ar(n)}' if n%2 and c else None
    elif b=='sir':
        s=max(ORD,key=lambda o:sim('القسم '+o,re.sub('.*القسم','القسم',t))) if 'القسم' in t else None; h=f'الصراع بين الحق والباطل - القسم {s}'
        x=None if not s else f'{ar(n)} {DOT} {h}' if n%2==0 else f'{h} {DOT} {ar(n)}'
    elif b=='hik':
        if sim(t,'الحكمة العملية')>.6 and len(le(t))<16: H[f'{b}:{n}:0']='الحكمة العملية'
        if len(L)>5 and not re.search('[\u0621-\u064a]{5}',L[last][0]) and len(L[last][0])<14 and '6' not in str(n): H[f'{b}:{n}:{last}']=str(n)
    if x:
        if sim(t,x)>=.55: H[f'{b}:{n}:0']=x
        elif t: miss.append((b,n,t))
json.dump(H,open(NB+'/heads.json','w',encoding='utf8'),ensure_ascii=False)
from collections import Counter; print(Counter(k.split(':')[0] for k in H),len(miss)); print(miss[:14])
