# listp.py: list files of round 3: made lines (brackets, raised numbers, slashes) + hard lines + new books + half of all from the old books
import json,glob,random,re,os
rd=lambda q:[l.strip() for f in sorted(glob.glob(q)) for l in open(f) if l.strip()]
RB=set()
for b in ('mky','mhs'):
    for f in glob.glob(f'nb/ros/{b}?.json'): RB|={f'{b}:{x[2]}:{x[3]}' for x in json.load(open(f)) if x[0]>.6}
k=lambda p:(lambda m:m and ':'.join(m.groups()))(re.match(r'([a-z]+)(\d+)_(\d+)_\d+\.',os.path.basename(p)))
N=[l.strip() for l in open('tr/trainN.txt') if 'datan9' in l and k(l.strip()) not in RB]; C=rd('tr/datac?.list'); D=rd('tr/datad?.list'); T=[l.strip() for l in open('tr/trainK.txt') if l.strip()]
bad=set(open('tr/badseq.txt').read().split()) if os.path.exists('tr/badseq.txt') else set()
print('new',len(N),'made',len(C),'hard',len(D),'old',len(T))
for name,sd in (('P',5),('Q',6)):
    r=random.Random(sd); X=r.sample(C,6500)+D+r.sample(N,6000)+r.sample(T,20000); r.shuffle(X); open(f'tr/train{name}.txt','w',newline='\n').write('\n'.join(X)+'\n'); print(name,len(X))
