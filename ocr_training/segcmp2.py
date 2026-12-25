# segcmp.py part parts step : old against new cutting on a spread of pages of every book
import sys,os,ctypes,json,warnings; warnings.filterwarnings('ignore'); import fitz; os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)),'..'))
part,parts,step=map(int,sys.argv[1:4]); F=[]
for l in ('old','new'):
    lib=ctypes.CDLL(os.path.abspath({'old':'nw/new2.dll','new':'nw/new3.dll'}[l])); f=lib.pdfar_segment; f.restype=ctypes.c_void_p; f.argtypes=[ctypes.c_char_p]+[ctypes.c_uint32]*4+[ctypes.c_char_p]; lib.pdfar_free.argtypes=[ctypes.c_void_p]; F.append((lib,f))
B='hik tuh huq nah sir nhn lay naf mhs mky mjb kshf subhi ala mntq jisr'.split(); J=[(b,n) for b in B for n in range(9,len(fitz.open(f'nb/{b}.pdf'))-3,step)][part::parts]; R={}
for b,n in J:
    p=fitz.open(f'nb/{b}.pdf')[n-1]; z=1700/p.rect.width; x=p.get_pixmap(matrix=fitz.Matrix(z,z),colorspace=fitz.csGRAY); o=[]
    for l,f in F:
        q=f(x.samples,x.width,x.height,x.stride,1,f'nw/_d{part}.png'.encode()); L=json.loads(ctypes.string_at(q)); l.pdfar_free(q); o.append([tuple(map(round,i['page_box'])) for c in L['blocks'] if c['kind']=='paragraph' for i in c['lines']])
    r=R.setdefault(b,[0,0,0,0,[]]); r[0]+=1; r[1]+=len(o[0]); r[2]+=len(o[1])
    if o[0]!=o[1]: r[3]+=1; r[4].append((n,len(o[0]),len(o[1])))
for b,r in R.items(): print(b,*r[:4],r[4][:5])
