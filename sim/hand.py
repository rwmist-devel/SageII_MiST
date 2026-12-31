import subprocess
def run(kind,data):
    o=subprocess.run(['./obj/term',str(kind)],input=data,capture_output=True).stdout.decode('latin1').split('\n')
    return [l.rstrip() for l in o[:25]],o[25:50],tuple(map(int,o[50].split())),bytes.fromhex(o[51]),int(o[52].split()[1])
ok=0
def t(name,kind,data,**w):
    global ok
    r,a,c,b,bells=run(kind,data); e=[]
    for k,v in w.items():
        if k=='cur' and c[:2]!=v: e.append(('cur',c[:2],v))
        if k=='rows':
            for y,x in v.items():
                if r[y]!=x: e.append((y,r[y],x))
        if k=='back' and b!=v: e.append((b,v))
        if k=='bells' and bells!=v: e.append(bells)
        if k=='att':
            for (y,x),v2 in v.items():
                if a[y][x]!=v2: e.append(('att',y,x,a[y][x],v2))
        if k=='shape' and c[2]!=v: e.append(c[2])
    ok+=not e
    if e: print('MAL',name,e)
L=b''.join(b'line%02d\r\n'%i for i in range(23))+b'line23'
E=b'\x1b'
# TeleVideo
t('posición',0,E+b'=%+X',cur=(5,12),rows={5:'           X'})
t('limpiar',0,L+b'\x1aA',rows={0:'A',1:'',23:''},cur=(0,1))
t('insertar línea',0,L+E+b'=" '+E+b'E',rows={1:'line01',2:'',3:'line02',23:'line22'},cur=(2,0))
t('borrar línea',0,L+E+b'=" '+E+b'R',rows={1:'line01',2:'line03',22:'line23',23:''})
t('letra',0,b'abcdef'+E+b'= !'+E+b'Q',rows={0:'a bcdef'}); t('letra2',0,b'abcdef'+E+b'= !'+E+b'W',rows={0:'acdef'})
t('fin de línea',0,L+E+b'=!$'+E+b'T',rows={1:'line',2:'line02'}); t('fin de pantalla',0,L+E+b'=!$'+E+b'Y',rows={0:'line00',1:'line',2:'',23:''})
t('salta en la 80',0,b'x'*80+b'y',rows={0:'x'*80,1:'y'},cur=(1,1)); t('rueda',0,L+b'\nZ',rows={0:'line01',22:'line23',23:'      Z'})
t('atributos',0,E+b'G4AB'+E+b'G0C'+E+b')D'+E+b'(E',rows={0:' AB CDE'},att={(0,0):'1',(0,1):'1',(0,3):'0',(0,4):'0',(0,5):'4',(0,6):'0'})
t('cursor',0,b'ab\x0b\x0c\x16\x08c\x1e',rows={1:'  c'},cur=(0,0)); t('pregunta',0,E+b'=%+'+E+b'?',back=b'%+\r')
t('línea de estado',0,E+b'fhello\rA',rows={24:'hello',0:'A'},cur=(0,1)); t('teclas programables',0,E+b'|11abc\x19Z',rows={0:'Z'})
t('timbre',0,b'\x07\x07',bells=2); t('tab',0,b'a\tb\tc',rows={0:'a       b       c'}); t('forma',0,E+b'.0',shape=0); t('forma3',0,E+b'.3',shape=1)
t('sube y abre',0,L+b'\x1e'+E+b'j',rows={0:'',1:'line00',23:'line22'}); t('modo inserción',0,b'world\r'+E+b'qhello '+E+b'r',rows={0:'hello world'})
t('flechas',0,b'\xff\x80\xff\x81\xff\x82\xff\x83\xff\x91\xff\x84',back=b'\x0b\x16\x0c\x08\x01@\r\x1e')
# H19
t('H19 posición',1,E+b'Y%+X',cur=(5,12),rows={5:'           X'}); t('H19 borrar',1,L+E+b'E',rows={0:'',23:''},cur=(0,0))
t('H19 L',1,L+E+b'Y" '+E+b'L',rows={2:'',3:'line02'}); t('H19 M',1,L+E+b'Y" '+E+b'M',rows={2:'line03',23:''})
t('H19 inverso',1,E+b'pA'+E+b'qB',att={(0,0):'1',(0,1):'0'}); t('H19 @',1,b'bc\r'+E+b'@a'+E+b'O',rows={0:'abc'})
t('H19 25',1,E+b'x1'+E+b'Y8 hi'+E+b'H',rows={24:'hi'},cur=(0,0)); t('H19 gráficos',1,E+b'Fa'+E+b'Ga',rows={0:chr(0xc0+0x12)+'a'})
t('H19 guarda',1,E+b'Y%+'+E+b'j'+E+b'H'+E+b'k',cur=(5,11)); t('H19 pregunta',1,E+b'Y%+'+E+b'n',back=E+b'Y%+'); t('H19 Z',1,E+b'Z',back=E+b'/K')
t('H19 no salta',1,b'x'*80,cur=(0,79)); t('H19 I',1,L+E+b'H'+E+b'I',rows={0:'',1:'line00'}); t('H19 J',1,L+E+b'Y"#'+E+b'J',rows={2:'lin',3:''})
t('H19 teclas',1,b'\xff\x80\xff\x83\xff\x91\xff\x96',back=E+b'A'+E+b'D'+E+b'S'+E+b'P')
# ANSI
t('ANSI 7 8',2,E+b'[5;9H'+E+b'7'+E+b'[H'+E+b'8',cur=(4,8)); t('ANSI 6n',2,E+b'[12;34H'+E+b'[6n',back=E+b'[12;34R'); t('ANSI 6n b',2,E+b'[6n',back=E+b'[1;1R'); t('ANSI c',2,E+b'[c',back=E+b'[?6c')
t('ANSI m',2,E+b'[4;7mA'+E+b'[mB',att={(0,0):'3',(0,1):'0'}); t('ANSI líneas',2,E+b'(0lqk'+E+b'(Bq',rows={0:''.join(chr(0xc0+ord(c)-0x5f) for c in 'lqk')+'q'})
t('ANSI ?25',2,E+b'[?25l',shape=0); t('ANSI teclas',2,b'\xff\x80\xff\x91\xff\x85',back=E+b'[A'+E+b'OP'+E+b'[2~'); t('ANSI c total',2,L+E+b'c',rows={0:'',23:''},cur=(0,0))
print(ok,'bien')
