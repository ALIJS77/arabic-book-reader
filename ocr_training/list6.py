# round 6 lists
import random
rd=lambda q:[l.strip() for l in open(q) if l.strip()]
N=[p for i in range(4) for p in rd(f'tr/datar6{i}.list')]; S=[p for i in range(2) for p in rd(f'tr/datas6{i}.list')]; T=rd('tr/trainT.txt')+rd('tr/trainU.txt'); T=sorted(set(T))
print('new',len(N),'made',len(S),'old',len(T))
for name,sd in (('V',11),('W',12)):
    r=random.Random(sd); X=N*2+S+r.sample(T,22000); r.shuffle(X); open(f'tr/train{name}.txt','w',newline='\n').write('\n'.join(X)+'\n'); print(name,len(X))
