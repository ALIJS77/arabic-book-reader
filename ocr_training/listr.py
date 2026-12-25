# listr.py: round 4: round 3's stock without the mhs lines whose text was wrong, their mended ones, more of the old books
import json,glob,random,re,os
rd=lambda q:[l.strip() for f in sorted(glob.glob(q)) for l in open(f) if l.strip()]
bad=set(json.load(open('nb/rdkeys.json'))); RB=set(); LA=r'(?<![\u0621-\u064a])([وفأ]?)(ل|م)أ(?![\u0621-\u064a])'
for b in ('mky','mhs'):
    for f in glob.glob(f'nb/ros/{b}?.json'): RB|={f'{b}:{x[2]}:{x[3]}' for x in json.load(open(f)) if x[0]>.6}
D={}; [D.update(json.load(open(f))) for f in glob.glob('nb/dag_?.json')]
for f in glob.glob('nb/w_?.json'):
    for r in json.load(open(f,encoding='utf8')):
        if r['b']=='mhs':
            k=f"mhs:{r['n']}:{r['i']}"
            if any(re.search(LA,x) for x in r['r']) or D.get(k,0)>r['r'][0].count('ٰ'): bad.add(k)
key=lambda p:(lambda m:m and ':'.join(m.groups()))(re.match(r'([a-z]+)(\d+)_(\d+)_\d+\.',os.path.basename(p)))
ok=lambda L:[p for p in L if key(p) not in bad]
N=[p for p in ok([l.strip() for l in open('tr/trainN.txt') if 'datan9' in l]) if key(p) not in RB]; C=ok(rd('tr/datac?.list')); H=ok(rd('tr/datad?.list')); E=rd('tr/datae?.list'); T=[l.strip() for l in open('tr/trainK.txt') if l.strip()]
print('bad',len(bad),'new',len(N),'made',len(C),'hard',len(H),'mended',len(E),'old',len(T))
for name,sd in (('R',7),('S',8)):
    r=random.Random(sd); X=r.sample(C,5500)+H+E*2+r.sample(N,6000)+r.sample(T,24000); r.shuffle(X); open(f'tr/train{name}.txt','w',newline='\n').write('\n'.join(X)+'\n'); print(name,len(X))
