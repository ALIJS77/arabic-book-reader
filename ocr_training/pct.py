# held-out made lines with percentages, and stray signs on the real pages
import sys,json,re; sys.argv=['x']; sys.path.insert(0,'tools3'); import vote as v, os
import random; from concurrent.futures import ThreadPoolExecutor as TP
R=v.R; R3=json.load(open(v.NB+'/vote3.json',encoding='utf8'))
MS=['L-16000','R-16000','S-8000','T-8000','T-24000','U-8000','U-24000']
for m in MS: k=m+':1.4'; print(m,'stray on real pages',[t[max(0,t.index('ژ')-15):t.index('ژ')+10] for t in R[k]+R3[k] if 'ژ' in t][:8])
os.chdir(v.H+'/../bk'); import synthp as p; random.seed(99); p.np.random.seed(99); C=p.load(); F=[a for a,w in p.FONTS.items() for _ in range(w)]; it=[]
while len(it)<150:
    d,t=p.line(C)
    if set(t)-p.ok or not 0<len(t)<150: continue
    try: im=p.render2(d,random.choice(F),random.randint(38,60))
    except Exception: continue
    if im is None: continue
    im=p.degrade(im); f=f'{v.NB}/l/_pc{len(it)}.png'; im.resize((round(im.size[0]*1.4),im.size[1]),3).save(f); it.append((f,t))
def go(m): return m,v.read([f for f,_ in it],m,'pc'+m)
with TP(4) as ex:
    for m,r in ex.map(go,MS):
        q=lambda s:sorted(re.findall(r'[0-9٠-٩،.]+ ?ژ',re.sub(r'ژ ?([0-9٠-٩،.]+)',r'\1ژ',s)))
        q=lambda s:s.count('ژ')
        print(m,'lines with the right count of signs',sum(q(a)==q(t) for (_,t),a in zip(it,r)),'/',len(it),'|',r[0],'|',r[5]); 
print(it[0][1],'|',it[5][1])
json.dump([t for _,t in it],open(v.NB+'/pct.json','w'),ensure_ascii=False)
