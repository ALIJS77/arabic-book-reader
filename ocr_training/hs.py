# hs.py model out book:page[:from:to] ... : read with one model, sheet + text to correct
import sys; from nblib import *; from PIL import ImageDraw; sys.stdout.reconfigure(encoding='utf-8')
J=[]
for a in sys.argv[3:]:
    b,n,*r=a.split(':'); f,t=map(int,r) if r else (0,999)
    for i,im in enumerate(crops(b,int(n))):
        if im is not None and f<=i<t: p=f'{NB}/l/_{sys.argv[2]}_{b}{n}_{i}.png'; im.resize((round(im.size[0]*1.4),im.size[1]),3).save(p); J.append((f'{b}:{n}:{i}',im,p))
for (k,_,p),t in zip(J,read([j[2] for j in J],sys.argv[1],sys.argv[2])): print(k,t); os.remove(p)
s=[(k,i.resize((round(i.size[0]*.75),round(i.size[1]*.75)),Image.LANCZOS)) for k,i,_ in J]; W=max(i.size[0] for _,i in s)+75
o=Image.new('L',(W,sum(i.size[1]-14 for _,i in s)+20),255); d=ImageDraw.Draw(o); y=0
for k,i in s: o.paste(i.crop((0,6,i.size[0],i.size[1]-8)),(W-i.size[0],y)); d.text((0,y+18),k,fill=0); y+=i.size[1]-14
o.save(f'{NB}/{sys.argv[2]}.png')
