# synths.py part parts count : like synthb.py, for the marks still misread: shadda with a vowel in otherwise bare print, tanwin on alef, small alef, point or comma after a vowelled word
# synthetic lines for the new books: full harakat, parentheses, footnote marks, straight quotes, spaced colons. args: part parts count
import sys,os; os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','bk')); sys.path.insert(0,'../tools3')
import random,re,numpy as np; from synth import *; from mklstmf import mk
from synth import _c,_al
def render2(text,p,px):
    # ⟦..⟧ = small and raised
    hf,ft,upem,_=font(p); ft.set_pixel_sizes(0,px); hf.scale=(px*64,px*64)
    runs=[]; sc=random.uniform(.5,.75); up=random.uniform(.25,.5)*px
    for k,g in enumerate(re.split('[⟦⟧]',text)): runs+=[(r,k%2) for r in re.split(r'([0-9٠-٩]+)',g) if r]
    gl=[]; x=0
    for r,small in reversed(runs):
        q0=round(px*sc) if small else px; hf.scale=(q0*64,q0*64)
        b=hb.Buffer(); b.add_str(r); num=bool(re.match(r'[0-9٠-٩]',r)); b.direction='ltr' if num else 'rtl'; b.script='Arab'; b.language='ar'
        if num: b.script='Arab'
        hb.shape(hf,b,{'kern':True})
        for i,q in zip(b.glyph_infos,b.glyph_positions):
            if i.codepoint==0: return None
            gl.append((i.codepoint,x+q.x_offset,q.y_offset+(round(up*64) if small else 0),q0)); x+=q.x_advance
    w=x//64+4*px; h=5*px; a=np.zeros((h,w),np.uint8); by=3*px
    for g,gx,gy,q0 in gl:
        ft.set_pixel_sizes(0,q0)
        ft.load_glyph(g,freetype.FT_LOAD_RENDER|freetype.FT_LOAD_NO_HINTING); bm=ft.glyph.bitmap
        if not bm.width: continue
        m=np.array(bm.buffer,np.uint8).reshape(bm.rows,bm.pitch)[:,:bm.width]
        x0=2*px+round(gx/64)+ft.glyph.bitmap_left; y0=by-round(gy/64)-ft.glyph.bitmap_top
        if x0<0 or y0<0 or y0+bm.rows>h or x0+bm.width>w: return None
        a[y0:y0+bm.rows,x0:x0+bm.width]=np.maximum(a[y0:y0+bm.rows,x0:x0+bm.width],m)
    ys,xs=np.where(a>60)
    if not len(ys): return None
    u=alef(p,px); pad=random.randint(6,14); j=random.uniform(-.12,.12)
    y0=int(min(ys.min(),by-(1.65+j)*u)); y1=int(max(ys.max()+1,by+(.9+j)*u))
    if y0<0 or y1>h: return None
    return Image.fromarray(255-np.pad(a[y0:y1,xs.min():xs.max()+1],pad))
HAR='\u064b-\u0652\u0670'; ok=set(open('../tr/chars.txt',encoding='utf8').read())|{' '}
def canon(t): return re.sub(f'([\u064b-\u0650\u0652])\u0651',lambda m:'\u0651'+m[1],t)
def load():
    o=[]
    for l in open('../corp/tash2.txt',encoding='utf8'):
        l=re.sub(r'\s+([.،؛:!؟])',r'\1',re.sub(r'[^\u0621-\u063a\u0641-\u0652\u0670\s.،؛:!؟«»]','',l.strip())); l=re.sub(r'\s+',' ',l)
        if len(l)>40: o.append(canon(l))
    return o
AR='٠١٢٣٤٥٦٧٨٩'; BR=os.environ.get('BR')=='1'; num=lambda a,b:''.join(AR[int(c)] for c in str(random.randint(a,b)))
V='\u064b-\u0650'; BR=False
HARD=re.compile(f'\u0651[{V}]|\u064b\u0627|\u0627\u064b|\u0670')
def line(C):
    r=random.random
    while 1:
        ws=random.choice(C).split(); K=[k for k,w in enumerate(ws) if HARD.search(w)]
        if K: break
    k=random.choice(K); n=random.randint(3,10); i=max(0,min(k-random.randrange(n),len(ws)-n)); ws=ws[i:i+n]; full=r()
    def dress(w):
        if full<.35: return w if r()<.93 else re.sub(f'[{HAR}]','',w)
        # bare print that marks the doubled letters, the tanwin and here and there a vowel
        two=r()<.8; o=''.join(re.findall(f'[^{HAR}]|\u0651[{V}]?|[\u064b-\u064d\u0670]|(?<!\u0651)[\u064e-\u0650\u0652]' if full>.85 else f'[^{HAR}]|\u0651[{V}]?|[\u064b\u0670]',w))
        if not two: o=re.sub(f'\u0651[{V}]','\u0651',o)
        return o if r()<.8 else re.sub(f'[{HAR}]','',o)
    ws=[dress(w) for w in ws]; 
    if r()<.7: ws=[w.replace('\u064b\u0627','\u0627\u064b') for w in ws]
    ws=[w for w in ws if re.search('[\u0621-\u064a]',w)]
    if not ws: return line(C)
    if r()<.35: ws=[re.sub('^((?:[وف]\u064e?)?)ه\u064e?ذ','\\1هٰذ',w) for w in ws]
    if r()<.12: ws=[re.sub('^((?:[وف]\u064e?)?ل)\u064e?ا$','\\1اٰ',w) for w in ws]
    if r()<.5: j=random.randrange(len(ws)); ws[j]=re.sub('[.،؛:!؟]+$','',ws[j])+random.choice('،،،..:؛؟')
    if r()<.25: j=random.randrange(len(ws)); ws[j]+=f'({num(1,40)})' if ws[j][-1] not in '.،؛:!؟' else ''
    if r()<.15: ws.insert(0,random.choice([f'({num(1,12)})',num(1,30)+'.']))
    q=r()
    if q<.12: ws[0]='﴿'+ws[0]; ws[-1]=re.sub('[.،؛:!؟]+$','',ws[-1])+'﴾'
    elif q<.25 and len(ws)>2: ws[0]='('+ws[0]; ws[1]+=')'
    t=canon(' '.join(ws)); d=t
    if r()<.35: d=re.sub(r'([.،؛:!؟]+)(?= |$)',r' \1',d)
    if r()<.7: d=re.sub(r'(?<=\S)(\([٠-٩0-9]+\))',r'⟦\1⟧',d)
    return d,t
if __name__=='__main__':
    part,parts,cnt=map(int,sys.argv[1:]); random.seed(2300+part); np.random.seed(2300+part); C=load(); it=[]; P=[p for p,w in FONTS.items() for _ in range(w)]; k=0
    while len(it)<cnt:
        d,t=line(C); (d,t)=(lambda z:(z,z))(str(random.randint(1,400)) if random.random()<.5 else random.choice(['الحكمة العملية','الحكمة النظرية','الفصل الأول','المقدمة','تمهيد','علم الأخلاق'])) if random.random()<.05 else (d,t); p=random.choice(P)
        if set(t)-ok or not 0<len(t)<150: continue
        try: im=render2(d,p,random.randint(38,60))
        except Exception as e: continue
        if im is None: continue
        if random.random()<.14: # a heading that stands on rules, as wide as the page
            a=np.asarray(im); W=random.choice([0,0,200,600,1000]); a=np.pad(a,((0,0),(W,0)),constant_values=255).copy(); h=len(a); y=int(h*random.uniform(.78,.86)); th=random.randint(2,5); gp=th+random.randint(3,7)
            for q in range(random.choice([1,2,3,3])):
                if y+q*gp+th<h: a[y+q*gp:y+q*gp+th]=0
            im=Image.fromarray(a)
        im=degrade(im); s=random.uniform(1.3,1.5); it.append((f's{part}_{k}',im.resize((round(im.size[0]*s),im.size[1]),3),t)); k+=1
        if len(it)%500==0: print(len(it),flush=True)
    if cnt<=20:
        W=1800; o=Image.new('L',(W,sum(i.size[1] for _,i,_ in it)),255); y=0
        for _,i,t in it: o.paste(i,(max(0,W-i.size[0]),y)); y+=i.size[1]; print(t)
        o.save('../nb/syns.png'); sys.exit()
    fs=mk(it,'../tr/datas6',marks_first=True); open(f'../tr/datas6{part}.list','w',newline='\n').write('\n'.join(os.path.abspath(f) for f in fs)+'\n'); print(part,len(it),len(fs))
