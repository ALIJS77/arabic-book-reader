# word errors of the 3-model vote on the nah test pages
import sys,os,runpy
sys.argv=['vote.py','D-16000:1.4']
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
import vote as v
R=v.R; ks=[k for k in ('D-16000:1.4','F-24000:1.4','G-5000:1.4')]
print([k in R for k in ks]); tot=0
import difflib
i0=0
for i,(g,im,t) in enumerate(v.L):
    if g=='first': continue
    r=v.vote([R[k][i] for k in ks]); d=v.diff(v.nf(t),v.nf(r))
    if d[0]: print(i,g,im.size,d); print('   GT',t); print('   RD',r)
