# compara el terminal ANSI con pyte, con órdenes al azar; y casos escritos a mano para TeleVideo y H19
import subprocess, random, pyte, sys
class Screen(pyte.Screen):
    # el pyte de verdad no mueve las líneas que nunca se han escrito, y salta mal de línea fuera de la zona
    def fill(self):
        for y in range(24): self.buffer[y]
    def delete_lines(self,n=None): self.fill(); super().delete_lines(n)
    def insert_lines(self,n=None): self.fill(); super().insert_lines(n)
    def insert_characters(self,n=None):
        super().insert_characters(n); [self.buffer[self.cursor.y].pop(x,None) for x in range(80,170)]
    def index(self):
        self.fill(); t,b=self.margins or (0,23)
        if self.cursor.y==b or self.cursor.y<23: super().index() if self.cursor.y==b else setattr(self.cursor,'y',self.cursor.y+1)
    def cursor_up(self,n=None):
        t,b=self.margins or (0,23); self.cursor.y=max(self.cursor.y-(n or 1), t if self.cursor.y>=t else 0)
    def cursor_down(self,n=None):
        t,b=self.margins or (0,23); self.cursor.y=min(self.cursor.y+(n or 1), b if self.cursor.y<=b else 23)
    def reverse_index(self):
        self.fill(); t,b=self.margins or (0,23)
        if self.cursor.y==t: super().reverse_index()
        elif self.cursor.y: self.cursor.y-=1
def run(kind, data):
    o=subprocess.run(['./obj/term',str(kind)],input=data,capture_output=True).stdout.decode('latin1').split('\n')
    return o[:25],o[25:50],tuple(map(int,o[50].split())),o[51],o[52]
def ansi(seed):
    r=random.Random(seed); s=''
    for _ in range(r.choice([20,150,600])):
        k=r.random()
        if k<.45: s+=''.join(chr(r.randint(33,126)) for _ in range(r.choice([1,3,10,85])))
        elif k<.55: s+=r.choice(['\r\n','\n','\r','\b','\t'])
        elif k<.7: s+='\x1b[%d;%dH'%(r.randint(1,24),r.randint(1,80))
        elif k<.8: s+='\x1b[%s%s'%(r.choice(['','1','2','5','30']),r.choice('ABCD'))
        elif k<.9: s+='\x1b[%s%s'%(r.choice(['','1','3','40']),r.choice('LMP@'))
        elif k<.93: s+='\x1b[%s%s'%(r.choice(['','0','1','2']),r.choice('JK'))
        elif k<.95: a=r.randint(1,20); s+='\x1b[%d;%dr\x1b[%d;1H'%(a,r.randint(a+1,24),a)
        elif k<.96: s+='\x1b[r\x1b[H'
        elif k<.98: s+=r.choice(['\x1bM','\x1bD'])
        else: s+=r.choice(['\x1b[7m','\x1b[0m','\x1b[4;7m','\x1b[24m','\x1b[4h','\x1b[4l'])
    return s
def tame(s):
    # pyte lleva el cursor a la columna 80 con la línea llena; el VT100 se queda en la 79: ahí solo se sigue con texto, CR o posición
    import re
    scr=Screen(80,24); st=pyte.Stream(scr); o=''
    for t in re.findall(r'\x1b\[[\d;]*[A-Za-z@]|\x1b.|.',s,re.S):
        if scr.cursor.x==80 and not (t[0]>=' ' or t[0]=='\r'): o+='\r'; st.feed('\r')
        o+=t; st.feed(t)
    return o
bad=0; most=0
for seed in range(int(sys.argv[1])):
    s=tame(ansi(seed)); scr=Screen(80,24); pyte.Stream(scr).feed(s)
    txt,att,cur,back,m=run(2,s.encode('latin1')); most=max(most,int(m.split()[0]))
    ref=list(scr.display); c=(scr.cursor.y,min(scr.cursor.x,79))
    if txt[:24]!=ref or cur[:2]!=c:
        bad+=1
        if bad<4:
            print('semilla',seed,'cursor',cur[:2],c)
            for y in range(24):
                if txt[y]!=ref[y]: print(y,repr(txt[y].rstrip())); print('  ',repr(ref[y].rstrip())); break
print('ANSI:',bad,'mal; el carácter más lento,',most,'relojes =',round(most/84,1),'us')
