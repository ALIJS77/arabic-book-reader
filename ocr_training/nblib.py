import json,os,subprocess,re,glob,html
from PIL import Image
NB=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','nb'); TD=os.path.join(NB,'..','td')
T=r"C:\Program Files\Tesseract-OCR\tesseract.exe"; BOOKS=['hik','tuh','huq','nah','sir']
def crops(b,n):
    """line images of a cut page, cropped like the app does"""
    L=json.load(open(f'{NB}/{b}/{n}.json')); s=Image.open(f'{NB}/{b}/{n}.png').convert('L'); u=L['unit']; p=max(6,round(.25*u)); o=[]
    for l in (l for c in L['blocks'] if c['kind']=='paragraph' for l in c['lines']):
        if not l['words']: o.append(None); continue
        a=min(w['x0'] for w in l['words']); z=max(w['x1'] for w in l['words']); bl=l['baseline']
        up=max(bl,round(1.65*u)); dn=max(l['sh']-bl,round(.9*u))
        c=s.crop((a,l['sy'],z,l['sy']+l['sh'])); im=Image.new('L',(z-a+2*p,up+dn+2*p),255); im.paste(c,(p,p+up-bl)); o.append(im)
    return o
def pages(b): return sorted(int(os.path.basename(f)[:-5]) for f in glob.glob(f'{NB}/{b}/*.json'))
def fixnum(t):
    # a word that starts with )1( and goes on with letters is wholly in drawing order
    t=re.sub(r'(?<!\S)[.،؛:!؟]*\)[٠-٩0-9]+\([^\s٠-٩0-9()]*[\u0621-\u064a]\S*',lambda m:re.sub('[٠-٩0-9]+',lambda d:d[0][::-1],m[0][::-1]).translate(str.maketrans('«»','»«')),t)
    # Tesseract leaves a word of digits and signs in drawing order: )١( is (١), :٤٤ is ٤٤:
    t=re.sub(r'(?<![^\s])([.،؛:!؟]*)\)([٠-٩0-9]+)\(',r'(\2)\1',t); return re.sub(r'(?<!\S)([:؛،.]{1})([٠-٩0-9]+)(?!\S)',r'\2\1',t)
def nz(t): t=fixnum(re.sub('[\u200e\u200f\u202a-\u202e]','',t)); return re.sub(r'\s+([.،؛:!؟»])',r'\1',re.sub('[\u200e\u200f\n]',' ',t)).strip()
NUM='[٠-٩0-9]+(?:[:/.,،-][٠-٩0-9]+)*'
def ornum(t,rtl):
    """same as fixNumberWord in the app: a word with a number, into reading order"""
    if not re.search('[٠-٩0-9]',t): return t
    turn=lambda x:x[::-1]; redraw=lambda x:re.sub(NUM,lambda m:m[0][::-1],x[::-1])
    if not re.search('[\u0621-\u064a]',t):
        o=re.search(r'[(\[]',t); c=re.search(r'[)\]]',t)
        return t if o and c and c.start()>o.start() else redraw(t)
    if rtl: return re.sub(NUM,lambda m:m[0][::-1],t)
    return t if re.match('[\u0621-\u064a]',t) else redraw(t).translate(str.maketrans('«»','»«'))
def numrun(W):
    # numbers next to each other come from left to right even in a right-to-left line: «[٤٤٠] ٤٥-»
    o=[]; run=[]
    for w in W+[(0,'ا')]:
        if re.search('[٠-٩0-9]',w[1]) and not re.search('[\u0621-\u064a]',w[1]): run.append(w); continue
        o+=sorted(run,key=lambda w:-w[0]); run=[]; o.append(w)
    return o[:-1]
def read(files,td,tag):
    """many line images with one model load; one text per image"""
    if not files: return []
    lst=f'{NB}/_{tag}.txt'; open(lst,'w',newline='\n').write('\n'.join(files)+'\n')
    o=subprocess.run([T,lst,'-','-l','ara','--tessdata-dir',f'{TD}/{td}','--psm','13','-c','tessedit_create_hocr=1'],capture_output=True,env=dict(os.environ,OMP_THREAD_LIMIT='1')).stdout.decode('utf8')
    # a line taken for left-to-right comes in drawing order: put it right by the boxes
    r=[]
    for pg in re.split("<div class='ocr_page'",o)[1:]:
        rtl=bool(re.search(r"<p class='ocr_par' dir='rtl'",pg)); W=[(int(x)+int(z),ornum(re.sub('[\u200e\u200f\u202a-\u202e]','',html.unescape(re.sub('<[^>]+>','',t))).strip(),rtl)) for x,z,t in re.findall(r"<span class='ocrx_word'[^>]*?bbox (\d+) \d+ (\d+) [^>]*>(.*?)</span>",pg,re.S)]
        r.append(nz(' '.join(t for _,t in (numrun(W) if rtl else sorted(W,key=lambda w:-w[0])))))
    assert len(r)==len(files),(len(r),len(files)); return r
