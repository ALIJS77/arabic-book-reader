import uharfbuzz as hb,freetype,random,re,sys,os,numpy as np
from PIL import Image,ImageFilter
W=r'C:\Windows\Fonts\\'[:-1]; F='../fonts/'
FONTS={W+'trado.ttf':6,W+'tradbdo.ttf':2,W+'simpo.ttf':2,W+'arabtype.ttf':1,W+'times.ttf':1,W+'majalla.ttf':1,F+'Amiri-Regular.ttf':4,F+'Amiri-Bold.ttf':1,F+'ScheherazadeNew-Regular.ttf':4,F+'ScheherazadeNew-Bold.ttf':1,F+'Lateef-Regular.ttf':1,F+'NotoNaskhArabic%5Bwght%5D.ttf':3,F+'MarkaziText%5Bwght%5D.ttf':1}
_c={}
def font(p):
    if p not in _c:
        f=hb.Face(hb.Blob.from_file_path(p)); _c[p]=(hb.Font(f),freetype.Face(p),f.upem,set(f.unicodes) if hasattr(f,'unicodes') else None)
    return _c[p]
def render(text,p,px):
    hf,ft,upem,_=font(p); ft.set_pixel_sizes(0,px); hf.scale=(px*64,px*64)
    runs=[r for r in re.split(r'([0-9٠-٩]+)',text) if r]
    gl=[]; x=0
    for r in reversed(runs):
        b=hb.Buffer(); b.add_str(r); num=bool(re.match(r'[0-9٠-٩]',r)); b.direction='ltr' if num else 'rtl'; b.script='Arab'; b.language='ar'
        if num: b.script='Arab'
        hb.shape(hf,b,{'kern':True})
        for i,q in zip(b.glyph_infos,b.glyph_positions):
            if i.codepoint==0: return None
            gl.append((i.codepoint,x+q.x_offset,q.y_offset)); x+=q.x_advance
    w=x//64+4*px; h=5*px; a=np.zeros((h,w),np.uint8); by=3*px
    for g,gx,gy in gl:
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
_al={}
def alef(p,px):
    if p not in _al:
        ft=font(p)[1]; ft.set_pixel_sizes(0,200); ft.load_char('ا',freetype.FT_LOAD_RENDER); _al[p]=ft.glyph.bitmap.rows/200
    return _al[p]*px
DICT=[w for w in open('../tr/words.txt',encoding='utf8').read().split('\n') if re.fullmatch('[\u0621-\u064a\u064b-\u0652\u0670]{2,12}',w)] if os.path.exists('../tr/words.txt') else []
YA=[w for w in DICT if w.endswith('ى')]
HARD=[w for w in DICT if re.search('^(ال|لل|بال|وال|فال)م[جحخ]|[صضطظسش]ي|يء$|سم[اي]|سماء|لم[اي]|عما|^(ف|و|ل|ك)?أل|هما|^تم|^لم|لت?م[رن]|^له',w)]
MANUAL='تمنّى فألفى ألفى لكأنّ كأنّ لكنّ المضيء بريء شيء سيماء سماء لهذا لها لهم سلمان كلمات أعماق اسماً تمّاراً التمر النمر الفظّ المختار المحدِّقة المحمّلة سريره شرّه سرّه ينهض النهاية يهدّد وفغر وأدرأ چه چرا چند هيچ پدر پسر گل گفت بزرگ ژرف أُمّه أُخرى يتلوّى أدّى سوّى تجلّى صلّى ولّى حتّى غنّى تبنّى'.split()
def degrade(im,rng=random):
    s=rng.uniform(.88,1.12); im=im.resize((max(8,int(im.size[0]*s*rng.uniform(.95,1.05))),max(8,int(im.size[1]*s))),Image.BICUBIC)
    im=im.filter(ImageFilter.GaussianBlur(rng.uniform(0,1.3)))
    if rng.random()<.75:
        a=np.array(im).astype(float)+np.random.normal(0,rng.uniform(0,22),(im.size[1],im.size[0])); im=Image.fromarray(np.where(a<rng.uniform(125,190),0,255).astype(np.uint8))
    return im
CONN='بتثجحخسشصضطظعغفقكلمنهيئ'
def variant(t,p):
    """returns (drawn text, truth)"""
    r=random.random
    t=re.sub(r'[()\[\]{}]','',t).replace('ـ','')
    ws=t.split(); n=random.randint(1,11); i=random.randrange(max(1,len(ws)-n+1)); ws=ws[i:i+n]; o=[]
    for w in ws:
        q=r()
        if q<.12: w=random.choice(DICT)
        elif q<.22: w=random.choice(HARD)
        elif q<.28: w=random.choice(YA)
        elif q<.36: w=random.choice(MANUAL)
        if w.endswith('ى') and r()<.6: w+='ٰ'
        elif re.search(r'[بتدرسلنكم]ا$',w) and r()<.2: w+='ً'
        elif len(w)>3 and r()<.08 and not re.search('[ً-ْٰ]',w):
            k=random.randrange(1,len(w)); 
            if w[k] in 'بتجدرسشصضطلمنوي': w=w[:k+1]+'ّ'+w[k+1:]
        elif len(w)>2 and r()<.03 and not re.search('[ً-ْٰ]',w): w=w[0]+random.choice('ًٌَُِّ'[2:])+w[1:]
        if r()<.05: w='«'+w+'»'
        if w[-1] not in '.،؛:!؟' and r()<.13: w+=random.choice(['،','،','،','.','.','؛',':','؟','!','..','...'])
        o.append(w)
    if r()<.05: o.insert(random.randrange(len(o)+1),''.join(random.choice('٠١٢٣٤٥٦٧٨٩') for _ in range(random.randint(1,4))))
    if r()<.05: o=[''.join(random.choice('٠١٢٣٤٥٦٧٨٩') for _ in range(random.randint(1,3)))]
    if r()<.05: o.insert(0,'-')
    truth=' '.join(o); d=[]
    kash=r()<.35; spc=r()<.4
    for w in o:
        if w=='-': w='ـــ'
        elif kash and r()<.35:
            ks=[k for k in range(len(w)-1) if w[k] in CONN and '\u0621'<w[k+1]<='\u064a']
            if ks: k=random.choice(ks); w=w[:k+1]+'ـ'*random.randint(1,3)+w[k+1:]
        if spc: w=re.sub(r'([.:!؟]+)$',r' \1',w)
        d.append(w)
    return ' '.join(d),truth
def corpus():
    c=[]
    for f in ('../old_ajaeb.txt','../o88b.txt'):
        for l in open(f,encoding='utf8',errors='ignore'):
            l=l.strip()
            if len(l)>20 and not re.search(r'[^\u0621-\u0652\u0670\s.،؛:!؟«»()٠-٩\[\]]',l): c.append(l)
    return c
