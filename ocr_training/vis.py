import regex,re
MIR=str.maketrans('()[]{}<>«»',')(][}{><»«')
def clusters(t): return regex.findall(r'\X',t)
def vis(t,marks_first=False,mirror=False):
    # logical -> visual (left to right) by grapheme cluster; digit/latin runs stay LTR
    out=[]; run=[]
    def flush():
        nonlocal run
        # neutral tail of an LTR run belongs to the RTL text
        tail=[]
        while run and not re.match(r'[0-9A-Za-z٠-٩۰-۹]',run[-1]): tail.insert(0,run.pop())
        out.append(''.join(run)) if run else None
        for x in tail: out.append(rt(x))
        run=[]
    def rt(c):
        if mirror: c=c.translate(MIR)
        if marks_first and len(c)>1: c=c[::-1]
        return c
    for c in clusters(t):
        if re.match(r'[0-9A-Za-z٠-٩۰-۹]',c) or (run and c in '.,:/-٫'): run.append(c)
        else:
            if run: flush()
            out.append(rt(c))
    if run: flush()
    return ''.join(reversed(out))
