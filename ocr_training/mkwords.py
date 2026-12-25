# mkwords.py tashkeela.txt : the app's word list (reader_app/assets/words.txt), from the public Tashkeela corpus.
# The commonest words first; a word seen once or twice only is marked with «-»: it exists, but no reading is changed to it.
import re,sys,os
from collections import Counter
t=re.sub('[\u064b-\u0652\u0670ـ]','',open(sys.argv[1],encoding='utf8').read())
c=Counter(w for w in re.findall('[\u0621-\u064a]+',t) if len(w)>2)
o=[w if n>2 else '-'+w for w,n in c.most_common()]
p=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','reader_app','assets','words.txt')
open(p,'w',encoding='utf8',newline='\n').write('\n'.join(o)+'\n'); print(len(o),os.path.getsize(p))
