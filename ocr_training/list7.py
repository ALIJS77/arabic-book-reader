# round 7 lists: the real verse lines of the scanned books, and enough of the old so that nothing is forgotten. No made line with verse brackets: nothing but a real verse stands between them
import random,json,os
rd=lambda q:[l.strip() for l in open(q) if l.strip()]
N=[p for i in range(4) for p in rd(f'tr/datarv{i}.list')]; dirof=lambda p:os.path.basename(os.path.dirname(p.replace('\\','/')))
out={p for p in json.load(open('nb/brk.json')) if dirof(p) in('datac','datas6')}
T=[p for p in sorted(set(rd('tr/trainV.txt')+rd('tr/trainW.txt'))) if p not in out]
print('verse lines',len(N),'old',len(T),'left out',len(out))
for name,sd in (('X',21),('Y',22)):
    r=random.Random(sd); X=N*3+r.sample(T,24000); r.shuffle(X); open(f'tr/train{name}.txt','w',newline='\n').write('\n'.join(X)+'\n'); print(name,len(X))
