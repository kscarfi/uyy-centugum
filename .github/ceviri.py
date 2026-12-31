"""Çeviri denetimi: python3 .github/ceviri.py        her L("…") metninin İngilizcesi var mı, unutulan Türkçe metin var mı
                    python3 .github/ceviri.py sar    en.txt'de karşılığı olan metinleri L("…") içine alır"""
import glob, re, sys

def lits(t):
    out=[]; n=len(t)
    def string(i,par):
        s=i
        if t.startswith('"""',i):
            j=t.index('"""',i+3)+3; out.append((s,j,'multi',par)); return j
        i+=1; me=len(out); out.append(None)
        while True:
            c=t[i]
            if c=='\\':
                if t[i+1]=='(':
                    i=code(i+2,me,True)
                else: i+=2
            elif c=='"': i+=1; break
            elif c=='\n': raise Exception('newline in string at line %d'%(t.count('\n',0,i)+1))
            else: i+=1
        out[me]=(s,i,'str',par); return i
    def code(i,par,paren):
        d=1 if paren else 0
        while i<n:
            c=t[i]
            if t.startswith('//',i): i=t.find('\n',i); i=n if i<0 else i; continue
            if t.startswith('/*',i): i=t.index('*/',i)+2; continue
            if c=='#' and t[i+1:i+2] in '"#':
                k=i
                while t[k]=='#': k+=1
                if t[k]=='"':
                    h='#'*(k-i); q='"""' if t.startswith('"""',k) else '"'
                    j=t.index(q+h,k+len(q))+len(q)+len(h); out.append((i,j,'raw',par)); i=j; continue
            if c=='/' and t[max(0,i-4):i]=='of: ':
                j=i+1; cls=False
                while True:
                    if t[j]=='\\': j+=2; continue
                    if t[j]=='[': cls=True
                    elif t[j]==']': cls=False
                    elif t[j]=='/' and not cls: break
                    j+=1
                i=j+1; continue
            if c=='"': i=string(i,par); continue
            if paren:
                if c=='(': d+=1
                elif c==')':
                    d-=1
                    if d==0: return i+1
            i+=1
        return i
    code(0,None,False)
    return out
def norm(x):
    """Swift literal -> key: every interpolation becomes {}."""
    b=x[1:-1]; out='';i=0
    while i<len(b):
        if b[i]=='\\' and b[i+1]=='(':
            d=1;i+=2;q=False
            # nested strings may hold parentheses: walk them with the scanner's rules
            while d:
                c=b[i]
                if c=='"':
                    i=skip(b,i); continue
                d+= (c=='(')-(c==')'); i+=1
            out+='{}'
        elif b[i]=='\\': out+=b[i:i+2]; i+=2
        else: out+=b[i]; i+=1
    return out
def skip(b,i):
    i+=1
    while b[i]!='"':
        if b[i]=='\\' and b[i+1]=='(':
            i+=2;d=1
            while d:
                if b[i]=='"': i=skip(b,i); continue
                d+=(b[i]=='(')-(b[i]==')'); i+=1
        elif b[i]=='\\': i+=2
        else: i+=1
    return i+1

SKIP = {'SelfTest.swift', 'LiveTest.swift', 'Snapshot.swift', 'L10n.swift'}
# Çevrilmeyecekler: klasör adları, arama sözcükleri, birimler, uygulamanın adı.
KEEP = {('Clipboard.swift', 'Pano'), ('Calc.swift', 'inç'), ('Calc.swift', 'deniz mili'), ('Calc.swift', 'sıvı oz'), ('Calc.swift', 'km/sa'),
        ('Calc.swift', 'dk'), ('Calc.swift', 'gün'), ('Calc.swift', 'dönüm'), ('*', 'Uyy Çentuğum!'), ('*', 'Uyy Çentuğum! {}'), ('*', 'ı'), ('*', 'İ'), ('*', 'ığşİĞŞ'), ('SettingsView.swift', 'Türkçe'), ('Windows.swift', 'Tasarım')}
table = {}
for n, l in enumerate(open('Resources/en.txt', encoding='utf-8').read().split('\n'), 1):
    if not l: continue
    k, _, v = l.partition('\t')
    if not v or k in table: sys.exit(f'en.txt:{n}: boş ya da iki kez: {k}')
    if v.count('{}') != k.count('{}') and len(re.findall(r'\{\d\}', v)) != k.count('{}'): sys.exit(f'en.txt:{n}: yer tutucular farklı: {k}')
    table[k] = v
bad, used, wrap = [], set(), 'sar' in sys.argv
for p in sorted(glob.glob('Sources/*.swift')):
    f = p.split('/')[-1]
    if f in SKIP: continue
    t = open(p, encoding='utf-8').read(); put = []
    for s, e, kind, par in lits(t):
        if kind != 'str': continue
        k = norm(t[s:e]); at = f'{p}:{t.count(chr(10), 0, s) + 1}'; inside = t[max(0, s - 2):s] == 'L('
        if inside:
            used.add(k)
            if k not in table: bad.append(f'{at}: İngilizcesi yok: {k}')
        elif (f, k) in KEEP or ('*', k) in KEEP: pass
        elif k in table and wrap: put += [(s, 'L('), (e, ')')]; used.add(k)
        elif k in table or re.search('[çğıöşüÇĞİÖŞÜ]', k): bad.append(f'{at}: L("…") içinde değil: {k}')
    if put:
        for i, x in sorted(put, key=lambda q: (q[0], q[1] == 'L('), reverse=True): t = t[:i] + x + t[i:]
        open(p, 'w', encoding='utf-8').write(t)
bad += [f'en.txt: artık kullanılmıyor: {k}' for k in table if k not in used]
print('\n'.join(bad) or f'Çeviri tamam: {len(table)} metin.')
sys.exit(bool(bad))
