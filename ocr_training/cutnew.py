# cutnew.py (3 new scanned books) part parts : cut every page of the 5 books that is not cut yet; list in nb/more3_<part>.json
import sys,os,ctypes,json,warnings; warnings.filterwarnings('ignore'); import fitz; os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','nb'))
lib=ctypes.CDLL(os.environ.get('PDFAR_DLL') or os.path.expanduser(r"~\.cargo-target\release\pdfar.dll")); f=lib.pdfar_segment; f.restype=ctypes.c_void_p
f.argtypes=[ctypes.c_char_p]+[ctypes.c_uint32]*4+[ctypes.c_char_p]; lib.pdfar_free.argtypes=[ctypes.c_void_p]
part,parts=int(sys.argv[1]),int(sys.argv[2]); D={b:fitz.open(b+'.pdf') for b in ('nhn','lay','naf','mhs','mky','mjb','kshf','subhi','ala','mntq','jisr')}
P=f'more3_{part}.json'; N=json.load(open(P)) if os.path.exists(P) else []
J=[(b,i) for b,d in D.items() for i in range(4,d.page_count-1)][part::parts]
for b,i in J:
    if os.path.exists(f'{b}/{i}.json'): continue
    p=D[b][i-1]; z=1700/p.rect.width; x=p.get_pixmap(matrix=fitz.Matrix(z,z),colorspace=fitz.csGRAY)
    q=f(x.samples,x.width,x.height,x.stride,1,f'{b}/{i}.png'.encode()); t=ctypes.string_at(q).decode(); lib.pdfar_free(q); json.loads(t)
    N.append([b,i]); json.dump(N,open(P,'w')); open(f'{b}/{i}.json','w').write(t)
print(part,len(N))
