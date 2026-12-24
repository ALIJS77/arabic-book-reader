import json,re; from collections import Counter
R=[r for p in range(4) for r in json.load(open(f'r3_{p}.json',encoding='utf8'))]
nz=lambda t:re.sub(r'\s+([.،؛:!؟»])',r'\1',re.sub('[\u200e\u200f]','',t)).strip()
for r in R: r['r']=[nz(x) for x in r['r']]
old={(n,i):nz(t) for n,i,t in json.load(open('picked.json',encoding='utf8'))}
D=set(w for w in open('../tr/words.txt',encoding='utf8').read().split('\n'))
st=lambda w:re.sub('[\u064b-\u0652\u0670]','',re.sub('[^\u0621-\u0652\u0670]','',w))
D|={st(w) for w in D}
agree=[r for r in R if len(set(r['r']))==1 and r['r'][0]]; dis=[r for r in R if len(set(r['r']))>1]
odd=[(r['n'],r['i'],[w for w in r['r'][0].split() if st(w) and st(w) not in D]) for r in agree]
odd=[o for o in odd if o[2]]
chg=[(r['n'],r['i']) for r in agree if (r['n'],r['i']) in old and old[r['n'],r['i']]!=r['r'][0]]
print(len(R),'agree',len(agree),'dis',len(dis),'agree with odd words',len(odd),'changed vs old',len(chg))
json.dump([agree,dis],open('m3.json','w',encoding='utf8'),ensure_ascii=False)
print(' '.join(f"{'/'.join(w)}@{n}:{i}" for n,i,w in odd))
