import json,re
from PIL import Image
def lines(n):
    L=json.load(open(f'g{n}s.json')); s=Image.open(f'g{n}s.png').convert('L'); u=L['unit']
    ls=[l for b in L['blocks'] if b['kind']=='paragraph' for l in b['lines']]
    gt=open(f'gt/{n}.txt',encoding='utf8').read().split('\n')
    p=max(6,round(.25*u))
    for i,(l,t) in enumerate(zip(ls,gt)):
        xs=[w['x0'] for w in l['words']]+[w['x1'] for w in l['words']]
        c=s.crop((min(xs),l['sy'],max(xs),l['sy']+l['sh'])); bl=l['baseline']
        # constant height around the baseline, so a lone digit keeps its size
        up=max(bl,round(1.65*u)); dn=max(l['sh']-bl,round(.9*u))
        o=Image.new('L',(c.size[0]+2*p,up+dn+2*p),255); o.paste(c,(p,p+up-bl))
        yield f'p{n}_{i:02d}',o,(None if t=='#' else re.sub(r'\s+([.،؛:!؟»])',r'\1',t))
