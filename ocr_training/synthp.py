# synthp.py part parts count : like synthb.py, lines with percentages. The sign is drawn as % or ٪; the text has ژ for it, a letter the model knows and Arabic books do not use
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
def line(C):
    r=random.random; ws=random.choice(C).split(); n=random.randint(3,11); i=random.randrange(max(1,len(ws)-n+1)); ws=ws[i:i+n]
    q=r()                                   # how much is vowelled
    if q<.4: ws=[re.sub(f'[{HAR}]','',w) if r()<.92 else w for w in ws]
    elif q<.5: ws=[''.join(c for c in w if not re.match(f'[{HAR}]',c) or c=='\u0651' or r()<.4) for w in ws]
    elif q<.8: ws=[re.sub('(ال?)\u0652?','\\1',w) if r()<.2 else w for w in ws]
    ws=[re.sub('^إن','ان',w) if r()<.02 else w for w in ws if w]
    if not ws: return line(C)
    def wrap(o,a,b):
        i=random.randrange(len(o)); j=min(len(o)-1,i+random.choice([0,0,1,2,3])); o[i]=a+o[i]; m=re.search(r'[.،؛:!؟]$',o[j])
        o[j]=(o[j][:-1]+b+m[0]) if m and i!=j else o[j]+b
    q=r()
    if BR and q<.5: wrap(ws,'[',']')
    elif q<.33: wrap(ws,'(',')')
    elif q<.45: wrap(ws,'«','»')
    elif q<.55: wrap(ws,'"','"')
    if r()<.35:
        k=random.randrange(len(ws)); m=re.search(r'[.،؛:!؟]+$',ws[k]); s=f'({num(1,9) if r()<.8 else num(10,40)})'
        ws[k]=ws[k][:m.start()]+s+m[0] if m else ws[k]+s
    if r()<.15: ws.insert(0,f'({num(1,12)})')
    if r()<.08: ws.append(random.choice(['ج','ص','ح'])+' '+num(1,400))
    if BR and r()<.5: k=random.random(); ws=[f'{random.randint(1,30)}-']+ws if k<.25 else ws+[str(random.randint(1,400))] if k<.4 else ws; w8=str.maketrans(AR,'0123456789'); ws=[w.translate(w8) for w in ws]
    if BR and r()<.1: ws.append('ج'+str(random.randint(1,9))+'،')
    for _ in range(1 if r()<.75 else 2):
        n=num(1,100) if r()<.9 else num(1,99)+'،'+num(1,9); k=random.randrange(len(ws)+1); g=r(); w=n+('ژ' if g<.5 else ' ژ')
        if g>.94: w='('+w+')'
        ws.insert(k,w); 
    if r()<.3: k=[i for i,w in enumerate(ws) if 'ژ' in w][0]; ws.insert(k,random.choice(['بنسبة','نسبة','ونسبة','حوالي','إلى','من','نحو']))
    t=' '.join(ws); d=t
    if r()<.35: d=re.sub(r'([.،؛:!؟]+)(?= |$)',r' \1',d)        # printed with a gap; text without
    if r()<.7: d=re.sub(r'(?<=\S)(\([٠-٩0-9]+\))',r'⟦\1⟧',d)
    if r()<.4: d=re.sub(r'"(?=\S)','" ',d,count=1) if d.count('"')==2 else d
    d=d.replace('ژ',random.choice('%%%٪'))
    return d,t
if __name__=='__main__':
    part,parts,cnt=map(int,sys.argv[1:]); random.seed(1700+part); np.random.seed(1700+part); C=load(); it=[]; P=[p for p,w in FONTS.items() for _ in range(w)]; k=0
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
        im=degrade(im); s=random.uniform(1.3,1.5); it.append((f'p{part}_{k}',im.resize((round(im.size[0]*s),im.size[1]),3),t)); k+=1
        if len(it)%500==0: print(len(it),flush=True)
    if cnt<=20:
        W=1800; o=Image.new('L',(W,sum(i.size[1] for _,i,_ in it)),255); y=0
        for _,i,t in it: o.paste(i,(max(0,W-i.size[0]),y)); y+=i.size[1]; print(t)
        o.save('../nb/synp.png'); sys.exit()
    fs=mk(it,'../tr/datap',marks_first=True); open(f'../tr/datap{part}.list','w',newline='\n').write('\n'.join(os.path.abspath(f) for f in fs)+'\n'); print(part,len(it),len(fs))
