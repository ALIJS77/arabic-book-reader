# verses.py: the app's own verse finder (pdfar_verses) for the training scripts. find(words,confs) ; pages(rows,models) -> (book,page),[(row,word)],words
import ctypes as C,json,os,sys
H=os.path.dirname(os.path.abspath(__file__)); _l=C.CDLL(os.environ.get('VDLL') or os.path.abspath(H+'/../nw/q2.dll')); _f=_l.pdfar_verses; _f.restype=C.c_void_p; _f.argtypes=[C.c_char_p]; _l.pdfar_free.argtypes=[C.c_void_p]
def find(words,conf=None):
    p=_f(json.dumps([[w,90 if conf is None else conf[i]] for i,w in enumerate(words)],ensure_ascii=False).encode()); r=json.loads(C.string_at(p)); _l.pdfar_free(p); return r
