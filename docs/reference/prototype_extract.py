# REFERENCE PROTOTYPE (Python + PyMuPDF) - NOT production code.
# It proves the extraction approach on corpus/word2010_alhadi.pdf:
#   * reads drawn GLYPHS + ToUnicode (page.get_texttrace), so the PDF's wrong /ActualText is ignored
#   * maps Arabic presentation forms to base letters, shadda ligatures FC5E-FC63 -> SHADDA + mark
#   * maps the Word Times New Roman "lillah" ligature glyph (gid 895) -> "لله"
#   * attaches zero-width marks to the base glyph whose LEFT edge equals the mark's x
#   * rebuilds logical order from geometry (stream is visual LTR), keeps digit/Latin runs LTR,
#     mirrors brackets in RTL runs
# Known gaps: spacing next to numbers ("( 248 )" -> "(248 )"), whitespace runs collapsed.
# Usage: python -I prototype_extract.py file.pdf 1,2,3
import sys; sys.stdout.reconfigure(encoding="utf-8")
import pymupdf, unicodedata, re
MARKS = set(chr(c) for c in list(range(0x064B,0x0660))+[0x0670]+list(range(0x06D6,0x06EE))+list(range(0x0610,0x061B))+list(range(0xFC5E,0xFC64)))
MIRROR = {'(':')',')':'(','{':'}','}':'{','[':']',']':'['}
LIG_GLYPHS = {('TimesNewRoman', 895): 'لله'}
def base(ch):
    o = ord(ch)
    if 0xFC5E<=o<=0xFC63:   # shadda ligatures: <isolated> SPACE + MARK + SHADDA -> SHADDA + MARK
        d = unicodedata.normalize('NFKD', ch).replace(' ','')
        return d[-1] + d[:-1]
    if 0xFB50 <= o <= 0xFDFF or 0xFE70 <= o <= 0xFEFC:
        return unicodedata.normalize('NFKC', ch)
    return ch
def is_ltr(c): 
    return c.isascii() and (c.isalnum())
NEUTRAL_IN_LTR='./:-_?=&%#'
def page_text(p):
    glyphs=[]
    for t in p.get_texttrace():
        for (u,gid,origin,bbox) in t["chars"]:
            ch = LIG_GLYPHS.get((t["font"],gid)) or (chr(u) if u>0 else '\uFFFD')
            glyphs.append(dict(c=ch, x0=bbox[0], x1=bbox[2], y=origin[1]))
    bases=[g for g in glyphs if g["c"] not in MARKS]
    for b in bases: b["m"]=[]
    for m in (g for g in glyphs if g["c"] in MARKS):   # attach to base: same left edge, nearest baseline
        cand=[b for b in bases if b["c"].strip() and abs(b["y"]-m["y"])<8]
        b=min(cand, key=lambda b: (abs(b["x0"]-m["x0"]), abs(b["y"]-m["y"])))
        b["m"].append(m["c"])
    lines=[]
    for g in bases:
        for L in lines:
            if abs(L["y"]-g["y"])<=3: L["g"].append(g); break
        else: lines.append(dict(y=g["y"], g=[g]))
    lines.sort(key=lambda L:L["y"])
    out=[]
    for L in lines:
        bases=L["g"]
        bases.sort(key=lambda g: -g["x0"])          # visual RTL -> logical
        toks=[b["c"] + ''.join(b["m"]) for b in bases]
        # re-reverse LTR runs (digits/latin and inner neutrals)
        res=[]; i=0
        while i<len(toks):
            if is_ltr(toks[i][0]):
                j=i
                while j+1<len(toks) and (is_ltr(toks[j+1][0]) or (toks[j+1] in NEUTRAL_IN_LTR and j+2<len(toks) and (is_ltr(toks[j+2][0]) or toks[j+2] in NEUTRAL_IN_LTR))): j+=1
                res+=toks[i:j+1][::-1]; i=j+1
            else:
                t=toks[i]; res.append(MIRROR.get(t,t)); i+=1
        s=''.join(''.join(base(x) for x in t) for t in res)
        out.append(' '.join(s.split()))
    return '\n'.join(o for o in out if o)
doc=pymupdf.open(sys.argv[1])
for pn in map(int, sys.argv[2].split(',')):
    print(f"===== page {pn}"); print(page_text(doc[pn-1]))
