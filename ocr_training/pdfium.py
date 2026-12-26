# pdfium.py: pages drawn as the app draws them (the same pdfium), and cut
import ctypes as C,os,json
S=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..'); P=C.CDLL(os.path.abspath(S+'/nw/pdfium.dll'))
def fn(n,r,*a): f=getattr(P,n); f.restype=r; f.argtypes=a; return f
V=C.c_void_p; I=C.c_int
fn('FPDF_InitLibrary',None)(); _load=fn('FPDF_LoadDocument',V,C.c_char_p,C.c_char_p); count=fn('FPDF_GetPageCount',I,V); _page=fn('FPDF_LoadPage',V,V,I); _w=fn('FPDF_GetPageWidthF',C.c_float,V); _h=fn('FPDF_GetPageHeightF',C.c_float,V)
_bm=fn('FPDFBitmap_CreateEx',V,I,I,I,V,I); _fill=fn('FPDFBitmap_FillRect',None,V,I,I,I,I,C.c_uint32); _r=fn('FPDF_RenderPageBitmap',None,V,V,I,I,I,I,I,I); _d=fn('FPDFBitmap_Destroy',None,V); _cp=fn('FPDF_ClosePage',None,V)
D={}
def doc(b):
    if b not in D: D[b]=_load(f'{S}/nb/{b}.pdf'.encode(),None); assert D[b],b
    return D[b]
def render(b,n,W=1700):
    p=_page(doc(b),n-1); w=W; h=round(W*_h(p)/_w(p)); buf=C.create_string_buffer(w*h*4); m=_bm(w,h,4,C.addressof(buf),w*4); _fill(m,0,0,w,h,0xFFFFFFFF); _r(m,p,0,0,w,h,0,1); _d(m); _cp(p); return buf,w,h
LIB={}
def cut(dll,b,n,png='nw/_pf.png',img=None):
    if dll not in LIB:
        l=C.CDLL(os.path.abspath(f'{S}/nw/{dll}.dll')); f=l.pdfar_segment; f.restype=V; f.argtypes=[C.c_char_p]+[C.c_uint32]*4+[C.c_char_p]; l.pdfar_free.argtypes=[V]; LIB[dll]=(l,f)
    l,f=LIB[dll]; buf,w,h=img or render(b,n); q=f(C.cast(buf,C.c_char_p),w,h,w*4,4,(S+'/'+png).encode()); r=json.loads(C.string_at(q)); l.pdfar_free(q); return r
