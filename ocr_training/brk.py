# made (not scanned) training lines that carry verse brackets -> nb/brk.json
import os,json,sys; from collections import Counter; from concurrent.futures import ThreadPoolExecutor
rd=lambda q:[l.strip() for l in open(q) if l.strip()]
T=sorted(set(rd('tr/trainV.txt')+rd('tr/trainW.txt'))); k='﴿'.encode(); k2='﴾'.encode()
def go(p):
    b=p[:-6]+'.box'
    x=open(b if os.path.exists(b) else p,'rb').read(); return k in x or k2 in x
with ThreadPoolExecutor(16) as ex: R=list(ex.map(go,T,chunksize=64))
d=lambda p:os.path.basename(os.path.dirname(p.replace('\\','/'))); c=Counter(map(d,T)); b=Counter(d(p) for p,r in zip(T,R) if r)
json.dump([p for p,r in zip(T,R) if r],open('nb/brk.json','w'))
for x,n in c.most_common(): print(x,n,'brackets',b[x],'e.g.',os.path.basename(next(p for p in T if d(p)==x)))
