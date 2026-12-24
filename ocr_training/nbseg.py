# nbseg.py book part parts : render and cut a spread of its pages -> nb/<book>/<page>.png/.json (strip)
import sys,os,fitz,ctypes,json; os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','nb'))
lib=ctypes.CDLL(os.environ["PDFAR_DLL"]); f=lib.pdfar_segment; f.restype=ctypes.c_void_p
f.argtypes=[ctypes.c_char_p]+[ctypes.c_uint32]*4+[ctypes.c_char_p]; lib.pdfar_free.argtypes=[ctypes.c_void_p]
b,part,parts=sys.argv[1],int(sys.argv[2]),int(sys.argv[3]); os.makedirs(b,exist_ok=True); d=fitz.open(b+'.pdf'); n=d.page_count
pages=sorted({round(8+(n-16)*k/69) for k in range(70)}); s=0
for k,i in enumerate(pages):
    if k%parts!=part: continue
    p=d[i-1]; z=1700/p.rect.width; x=p.get_pixmap(matrix=fitz.Matrix(z,z),colorspace=fitz.csGRAY)
    q=f(x.samples,x.width,x.height,x.stride,1,f'{b}/{i}.png'.encode()); t=ctypes.string_at(q).decode(); lib.pdfar_free(q); open(f'{b}/{i}.json','w').write(t)
    s+=sum(len(c['lines']) for c in json.loads(t)['blocks'] if c['kind']=='paragraph')
print(b,part,len(pages),'lines',s)
