# split the mixed clusters again, finer. args: book K clusters(comma)
import sys,glob,numpy as np; from PIL import Image,ImageDraw
b,K,S0=sys.argv[1],int(sys.argv[2]),[int(x) for x in sys.argv[3].split(',')]; F=sorted(glob.glob(f'nb/mk_{b}[0-9]*.npz'))[::(4 if b=='nah' else 1)]; X=np.concatenate([np.load(f)['X'] for f in F]).reshape(-1,1024).astype(np.float32)/255
C=np.load(f'nb/mkc_{b}.npy'); D=lambda A,C:(A**2).sum(1)[:,None]-2*A@C.T+(C**2).sum(1); a=D(X,C).argmin(1); X=X[np.isin(a,S0)]; r=np.random.default_rng(2); C=X[r.choice(len(X),K,False)]
for _ in range(40):
    a=D(X,C).argmin(1); C=np.array([X[a==k].mean(0) if (a==k).any() else X[r.integers(len(X))] for k in range(K)])
a=D(X,C).argmin(1); n=np.bincount(a,minlength=K); od=np.argsort(-n); C=C[od]; n=n[od]; a=np.argsort(od)[a]; np.save(f'nb/mkc2_{b}.npy',C)
o=Image.new('L',(1500,(K+1)//2*52+10),40); d=ImageDraw.Draw(o)
for k in range(K):
    x,y=(k%2)*750,(k//2)*52; d.text((x+2,y+15),f'{k}:{n[k]}',fill=255); I=np.flatnonzero(a==k)
    for j,z in enumerate([C[k]]+[X[i] for i in r.choice(I,min(12,len(I)),False)]): o.paste(Image.fromarray((255-z.reshape(32,32)*255).astype(np.uint8)).resize((48,48)),(x+70+j*51,y+2))
o.save('nb/mkc2.png')
