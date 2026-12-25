import sys,glob,numpy as np; from PIL import Image,ImageDraw
b,K=sys.argv[1],int(sys.argv[2]); F=sorted(glob.glob(f'nb/mk_{b}[0-9]*.npz'))[::4]; X=np.concatenate([np.load(f)['X'] for f in F]).reshape(-1,1024).astype(np.float32)/255
r=np.random.default_rng(1); S=X[r.choice(len(X),min(12000,len(X)),False)]; C=S[r.choice(len(S),K,False)]
D=lambda A:(A**2).sum(1)[:,None]-2*A@C.T+(C**2).sum(1)
for _ in range(25):
    a=D(S).argmin(1); C=np.array([S[a==k].mean(0) if (a==k).any() else S[r.integers(len(S))] for k in range(K)])
a=D(X).argmin(1); n=np.bincount(a,minlength=K); od=np.argsort(-n); C=C[od]; n=n[od]; a=np.argsort(od)[a]
np.save(f'nb/mkc_{b}.npy',C)
o=Image.new('L',(1500,K//2*52+10),40); d=ImageDraw.Draw(o)
for k in range(K):
    x,y=(k%2)*750,(k//2)*52; d.text((x+2,y+15),f'{k}:{n[k]}',fill=255); I=np.flatnonzero(a==k)
    for j,z in enumerate([C[k]]+[X[i] for i in r.choice(I,min(12,len(I)),False)]): o.paste(Image.fromarray((255-z.reshape(32,32)*255).astype(np.uint8)).resize((48,48)),(x+70+j*51,y+2))
o.save('nb/mkc.png')
