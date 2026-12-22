#!/usr/bin/env python3
# Draws Port's own pixel-art pictures for Steam's four seasonal sales, shown on the Discover page's sale card.
#   scripts/sale-art.py        writes Sources/Port/Sales/sale-{winter,spring,summer,autumn}.png
# Each is drawn 280 by 100 and enlarged without smoothing. Nothing but Python is needed.
import zlib, struct, math, random, sys, os
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'Sources', 'Port', 'Sales')
W, H, S = 280, 100, 7   # 1960 by 700: the card at its widest, on a Retina screen
BAYER = [[0,8,2,10],[12,4,14,6],[3,11,1,9],[15,7,13,5]]
def hexc(h): return tuple(int(h[i:i+2],16) for i in (1,3,5))
class C:
    def __init__(s): s.p=[[(0,0,0)]*W for _ in range(H)]
    def px(s,x,y,c):
        x=int(x);y=int(y)
        if 0<=x<W and 0<=y<H: s.p[y][x]=c if isinstance(c,tuple) else hexc(c)
    def get(s,x,y): return s.p[max(0,min(H-1,int(y)))][max(0,min(W-1,int(x)))]
    def rect(s,x,y,w,h,c):
        for j in range(int(y),int(y+h)):
            for i in range(int(x),int(x+w)): s.px(i,j,c)
    def circle(s,cx,cy,r,c,test=None):
        for j in range(int(cy-r),int(cy+r)+1):
            for i in range(int(cx-r),int(cx+r)+1):
                if (i-cx)**2+(j-cy)**2<=r*r+r*0.3 and (test is None or test(i,j)): s.px(i,j,c)
    def grad(s,y0,y1,cols):
        cols=[hexc(c) for c in cols]; n=len(cols)-1
        for y in range(y0,y1):
            t=(y-y0)/max(1,y1-y0-1)*n; b=min(n-1,int(t)); f=t-b
            for x in range(W): s.p[y][x]=cols[b+1] if f>(BAYER[y%4][x%4]+0.5)/16 else cols[b]
    def save(s,name):
        raw=bytearray()
        for row in s.p:
            line=bytearray([0])
            for c in row: line+=bytes(c)*S
            for _ in range(S): raw+=line
        def chunk(t,d): return struct.pack('>I',len(d))+t+d+struct.pack('>I',zlib.crc32(t+d))
        open(name,'wb').write(b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',W*S,H*S,8,2,0,0,0))+chunk(b'IDAT',zlib.compress(bytes(raw),9))+chunk(b'IEND',b''))
F={'A':"01110 10001 10001 11111 10001 10001 10001",'E':"11111 10000 10000 11110 10000 10000 11111",'G':"01111 10000 10000 10111 10001 10001 01111",
'I':"11111 00100 00100 00100 00100 00100 11111",'L':"10000 10000 10000 10000 10000 10000 11111",'M':"10001 11011 10101 10101 10001 10001 10001",
'N':"10001 11001 10101 10101 10011 10001 10001",'P':"11110 10001 10001 11110 10000 10000 10000",'R':"11110 10001 10001 11110 10100 10010 10001",
'S':"01111 10000 10000 01110 00001 00001 11110",'T':"11111 00100 00100 00100 00100 00100 00100",'U':"10001 10001 10001 10001 10001 10001 01110",
'W':"10001 10001 10001 10101 10101 11011 10001",' ':"00000 "*7}
def textw(t,k): return len(t)*6*k-k
def text(c,t,x,y,k,fill,hi,edge,shadow):
    cells=set()
    for n,ch in enumerate(t):
        for j,row in enumerate(F[ch].split()):
            for i,b in enumerate(row):
                if b=='1':
                    for a in range(k):
                        for d in range(k): cells.add((x+n*6*k+i*k+a,y+j*k+d))
    out=set()
    for (i,j) in cells:
        for a in (-1,0,1):
            for d in (-1,0,1): out.add((i+a,j+d))
    for (i,j) in out: c.px(i+2,j+2,shadow)
    for (i,j) in out: c.px(i,j,edge)
    top=y+7*k*0.45
    for (i,j) in cells: c.px(i,j,hi if j<top else fill)
def title(c,season,fill,hi,edge,shadow,small):
    right=270
    text(c,"STEAM",right-textw("STEAM",2),10,2,small,small,edge,shadow)
    text(c,season,right-textw(season,4),29,4,fill,hi,edge,shadow)
    text(c,"SALE",right-textw("SALE",4),63,4,fill,hi,edge,shadow)
def ridge(r,base,amp,rough,f1,f2):
    ph=r.random()*9; ph2=r.random()*9; d=0; out=[]
    for x in range(W):
        d=max(-rough,min(rough,d+r.choice([-1,0,0,1])))
        out.append(int(base-amp*(0.6*math.sin(x*f1+ph)+0.4*math.sin(x*f2+ph2))+d))
    return out
def fill_ridge(c,hs,col,y1=H,cap=None,capd=3):
    for x,h in enumerate(hs):
        for y in range(h,y1): c.px(x,y,cap if cap and y-h<capd-(x+h)%2 else col)
def pine(c,x,base,h,dark,mid,snow):
    c.rect(x-1,base-3,2,4,'#3a2a2a')
    tiers=max(3,h//6); y=base-3
    for t in range(tiers):
        w=int((tiers-t)*h/tiers*0.36)+2; th=h//tiers+2
        for j in range(th):
            ww=int(w*(th-j)/th)+1; yy=y-j
            for i in range(-ww,ww+1):
                col=mid if i<0 else dark
                if snow and j>=th-2-(abs(i)%2) and abs(i)<ww-0: col=snow if i<=0 else '#b9c8ea'
                c.px(x+i,yy,col)
        y-=th-3
def winter():
    r=random.Random(7); c=C()
    c.grad(0,70,['#0d1030','#151a4a','#23307a','#3a4aa0','#6a6ec0','#a58ad0'])
    for _ in range(70):
        x,y=r.randrange(W),r.randrange(55); c.px(x,y,r.choice(['#ffffff','#c8d4ff','#8fa0e0']))
    for k in range(3):  # aurora
        ph=r.random()*6
        for x in range(W):
            y0=int(12+k*7+5*math.sin(x*0.035+ph)+2*math.sin(x*0.11+ph))
            for j in range(7):
                if j<1 or BAYER[(y0+j)%4][x%4]>j*2.4: c.px(x,y0+j,['#5ff0c0','#46c8c8','#7a8cf0'][k])
    c.circle(52,24,13,'#f4f1d8'); c.circle(48,21,3,'#dcd8ba'); c.circle(57,29,2,'#dcd8ba'); c.circle(54,18,1,'#dcd8ba')
    fill_ridge(c,ridge(r,52,9,3,0.035,0.09),'#39407f',cap='#c9d2f4',capd=4)
    fill_ridge(c,ridge(r,62,6,2,0.05,0.13),'#272c5e',cap='#8f9bd8',capd=2)
    ground=ridge(r,80,3,1,0.03,0.07)
    for x in [12,30,96,118,140,170,205,236,262]: pine(c,x,ground[x]+2,r.randrange(18,30),'#13352f','#1c4a3f','#eef3ff')
    # cabin
    bx,by=64,ground[70]-9
    c.rect(bx,by,22,11,'#6b3f2a'); c.rect(bx,by,22,1,'#4a2a1c')
    for j in range(8):
        for i in range(-j-2,j+3): c.px(bx+11+i,by-8+j,'#eef3ff' if j<8 and (i<=-j+2 or j<2 or i<0 and j<3) else '#8b4a3a')
    for i in range(-10,11): c.px(bx+11+i,by-1,'#eef3ff'); 
    c.rect(bx+4,by+3,5,5,'#ffd86a'); c.rect(bx+6,by+3,1,5,'#6b3f2a'); c.rect(bx+4,by+5,5,1,'#6b3f2a'); c.rect(bx+14,by+3,5,8,'#3d2218')
    c.rect(bx+16,by-12,3,6,'#4a2a1c'); c.rect(bx+16,by-13,3,1,'#eef3ff')
    for k,(dx,dy) in enumerate([(1,-16),(2,-19),(4,-22),(5,-26)]): c.circle(bx+17+dx,by+dy,1+k*0.5,'#8f9bd8')
    fill_ridge(c,ground,'#dfe7fb',cap='#ffffff',capd=2)
    for x in range(W):
        for y in range(ground[x]+4,H):
            if BAYER[y%4][x%4]<(y-ground[x])*0.9: c.px(x,y,'#b9c8ea')
    # snowman
    sx,sy=38,ground[38]
    c.circle(sx,sy-4,6,'#ffffff'); c.circle(sx,sy-13,4,'#ffffff'); c.circle(sx+2,sy-3,5,'#ffffff',lambda i,j:i>sx+2 and False)
    for j in range(-10,3):
        for i in range(3,7): 
            if (i)**2+(j+4)**2<=40 and i>3: c.px(sx+i,sy+j,'#c9d2f4')
    c.px(sx-2,sy-14,'#1a1a2a'); c.px(sx+1,sy-14,'#1a1a2a'); c.rect(sx,sy-13,3,1,'#ff8a3c'); c.rect(sx-4,sy-10,9,2,'#d8405a'); c.rect(sx+3,sy-9,2,4,'#d8405a')
    c.rect(sx-3,sy-21,7,4,'#23233a'); c.rect(sx-5,sy-17,11,1,'#23233a'); c.px(sx,sy-6,'#1a1a2a'); c.px(sx,sy-2,'#1a1a2a')
    for _ in range(120):
        x,y=r.randrange(W),r.randrange(H); c.px(x,y,'#ffffff')
        if r.random()<0.25: c.px(x+1,y,'#ffffff'); c.px(x,y+1,'#ffffff'); c.px(x+1,y+1,'#ffffff')
    title(c,"WINTER",'#bfe3ff','#ffffff','#141a4a','#0a0d28','#8fe8d0'); c.save(OUT+'/sale-winter.png')
def cloud(c,x,y,w,col='#ffffff',sh='#e4ecfa'):
    for k in range(w//5):
        rr=3+(k*7%4); c.circle(x+k*5,y-rr//2,rr,col)
    c.rect(x-3,y,w+2,3,col); c.rect(x-1,y+3,w-2,1,sh)
def spring():
    r=random.Random(11); c=C()
    c.grad(0,75,['#6ec3f4','#8fd3f7','#b6e3f8','#d9f0f4','#fbe9d8','#ffd9cf'])
    c.circle(232,16,9,'#fff6c8'); c.circle(232,16,7,'#fffbe6')
    cloud(c,96,18,34); cloud(c,150,34,22); cloud(c,10,40,26); cloud(c,190,12,18)
    fill_ridge(c,ridge(r,60,7,1,0.03,0.08),'#8fd0a0')
    fill_ridge(c,ridge(r,70,6,1,0.04,0.1),'#5cba6a',cap='#7fd486',capd=2)
    g=ridge(r,82,4,0,0.035,0.09)
    fill_ridge(c,g,'#3d9c4c',cap='#63c85e',capd=2)
    for x in range(W):
        for y in range(g[x]+3,H):
            if BAYER[y%4][x%4]<(y-g[x])*0.8: c.px(x,y,'#2e8444')
    # tree
    tx=62; ty=g[tx]+2
    for j in range(34):
        w=4 if j<6 else 3 if j<20 else 2
        off=int(2*math.sin(j*0.12))
        c.rect(tx-w//2+off,ty-j,w,1,'#6a4030'); c.px(tx-w//2+off,ty-j,'#4c2b22')
    for (dx,dy,ln,sg) in [(0,-22,16,-1),(1,-24,18,1),(0,-30,10,-1),(1,-17,12,1)]:
        for k in range(ln): c.px(tx+sg*k+dx,ty+dy-int(k*0.55),'#5a3428'); c.px(tx+sg*k+dx,ty+dy-int(k*0.55)+1,'#6a4030')
    blobs=[(-20,-34,10),(-6,-44,12),(12,-40,11),(24,-32,9),(-28,-26,7),(2,-32,9),(18,-48,7),(-14,-50,7),(30,-24,6),(-10,-28,7)]
    for (dx,dy,rr) in blobs: c.circle(tx+dx,ty+dy+2,rr,'#d9628f')
    for (dx,dy,rr) in blobs: c.circle(tx+dx,ty+dy,rr,'#f58fb4')
    for (dx,dy,rr) in blobs: c.circle(tx+dx-2,ty+dy-2,rr-3,'#ffb7d0',lambda i,j:BAYER[j%4][i%4]<11)
    for (dx,dy,rr) in blobs:
        for _ in range(rr): c.px(tx+dx+r.randrange(-rr,rr),ty+dy+r.randrange(-rr,rr-2),'#ffe3ee')
    for _ in range(46):
        x=r.randrange(10,150); y=r.randrange(30,96); c.px(x,y,'#ffc2d8'); c.px(x+1,y+r.choice([0,1]),'#f58fb4')
    for _ in range(70):
        x=r.randrange(W); y=g[x]+r.randrange(3,16)
        if y<H-1:
            col=r.choice(['#fff27a','#ffffff','#ff8fb8','#c9a6ff']); c.px(x,y,col); c.px(x,y+1,'#256e38')
            if r.random()<0.4: c.px(x-1,y,col); c.px(x+1,y,col); c.px(x,y-1,col); c.px(x,y,'#ffd23a')
    # butterflies/birds
    for (x,y) in [(118,48),(200,26),(214,31)]: c.px(x,y,'#3a4a6a'); c.px(x-1,y-1,'#3a4a6a'); c.px(x+1,y-1,'#3a4a6a'); c.px(x-2,y,'#3a4a6a'); c.px(x+2,y,'#3a4a6a')
    title(c,"SPRING",'#ff7fae','#ffffff','#7a2350','#2c6a48','#fff6c8'); c.save(OUT+'/sale-spring.png')
def palm(c,x,base,h,lean,trunk,trunk2,leaf,leaf2):
    tops=None
    for j in range(h):
        xx=x+int(lean*(j/h)**2); c.rect(xx,base-j,3 if j<h*0.5 else 2,1,trunk2 if j%3==0 else trunk); tops=(xx+1,base-j)
    tx,ty=tops
    for ang,ln in [(-2.7,20),(-2.2,22),(-1.6,16),(-1.0,22),(-0.45,20),(-3.3,15),(0.15,15)]:
        for k in range(ln):
            t=k/ln; fx=tx+math.cos(ang)*k; fy=ty+math.sin(ang)*k*0.75+t*t*ln*0.55
            c.px(fx,fy,leaf2); c.px(fx,fy+1,leaf)
            if k%2==0 and k>2:
                for d in range(1,int(5*(1-abs(t-0.5)))+1): c.px(fx,fy+1+d,leaf if d%2 else leaf2)
    c.circle(tx-1,ty+2,1,'#6a3a1a'); c.circle(tx+2,ty+3,1,'#6a3a1a')
def summer():
    r=random.Random(5); c=C()
    hz=58
    c.grad(0,hz,['#1e8fe0','#35a8f0','#5cc0f6','#8fd8fa','#c4ecfb'])
    sx,sy=104,20
    for k in range(12):   # rays
        a=k*math.pi/6
        for d in range(15,21): c.px(sx+math.cos(a)*d,sy+math.sin(a)*d,'#fff6a8')
    c.circle(sx,sy,12,'#ffd83a'); c.circle(sx-1,sy-1,10,'#ffec6a'); c.circle(sx-3,sy-3,5,'#fff8b8',lambda a,b:BAYER[b%4][a%4]<10)
    cloud(c,150,16,34); cloud(c,214,36,24); cloud(c,8,12,20)
    for (x,y) in [(176,34),(186,30),(140,40)]:
        for i in range(-3,4): c.px(x+i,y-abs(i)//2 if i else y,'#3a5a7a')
    c.grad(hz,H,['#1a8fd0','#22a8d8','#2cc4d8','#4adcd0','#8af0d8'])
    c.rect(0,hz,W,1,'#d8f6ff')
    for y in range(hz+2,H):
        d=y-hz
        for _ in range(4):
            x=r.randrange(W); c.rect(x,y,r.randrange(3,8+d//4),1,'#bff4ff' if y%2 else '#6ad8ea')
        half=int(5+d*0.5)
        for x in range(sx-half,sx+half):
            if y%2==0 and (x*7+y*13)%(3+d//6)<2: c.px(x,y,'#fff6a8')
    for x in range(168,222):   # far island
        hgt=int(6*math.sin((x-168)/54*math.pi)); c.rect(x,hz-hgt,1,hgt,'#3aa05a')
        if hgt>1: c.px(x,hz-hgt,'#6ac86a'); c.px(x,hz-1,'#f0dc9a')
    bx=136; c.rect(bx,hz-3,11,2,'#d8482a'); c.rect(bx+1,hz-1,9,1,'#8a2a1a')   # sailboat
    for j in range(10): c.rect(bx+5,hz-14+j,1+j//2,1,'#ffffff'); c.rect(bx+4-j//3,hz-11+j if j<8 else hz-4,1+j//3 if j<8 else 0,1,'#ffe07a')
    c.rect(bx+4,hz-15,1,12,'#5a3424')
    sand=[int(78-5*math.exp(-((x-30)/60)**2)+2*math.sin(x*0.045)+x*0.035) for x in range(W)]   # the beach
    for x in range(W):
        for y in range(sand[x],H):
            dd=y-sand[x]; c.px(x,y,'#ffffff' if dd<1 else '#fff0c0' if dd<2 else '#f6d88a')
            if dd>2 and BAYER[y%4][x%4]<dd*0.7: c.px(x,y,'#e8c070')
    for _ in range(60):
        x=r.randrange(W); y=sand[x]+r.randrange(3,20)
        if y<H: c.px(x,y,r.choice(['#fff6d8','#d8a85a']))
    palm(c,24,sand[24]+3,50,14,'#8a5a30','#6a4020','#2a9a4a','#5acc5a'); palm(c,52,sand[52]+3,36,-9,'#8a5a30','#6a4020','#238a44','#4cbc54')
    ux,uy=96,sand[96]+2   # umbrella, towel and ball
    c.rect(ux,uy-20,1,22,'#f4f4f4')
    for j in range(8):
        w=6+j*2 if j<6 else 16
        for i in range(-w,w+1):
            if j<6 or abs(i)%8<5: c.px(ux+i,uy-27+j,'#f04a4a' if (i+40)//6%2 else '#ffffff')
    c.rect(ux+8,uy+3,20,4,'#3ab0f0'); c.rect(ux+8,uy+4,20,1,'#ffffff'); c.rect(ux+8,uy+6,20,1,'#1a80c8')
    c.circle(ux-14,uy+4,4,'#ffffff'); c.circle(ux-14,uy+4,4,'#f04a4a',lambda a,b:a<ux-14 and b<uy+4); c.circle(ux-14,uy+4,4,'#ffd83a',lambda a,b:a>=ux-14 and b>=uy+4); c.circle(ux-14,uy+4,4,'#3ab0f0',lambda a,b:a<ux-14 and b>=uy+4)
    px,py=68,sand[68]+11   # someone waving, in a sun hat
    skin,dark='#e0915f','#b86a40'
    c.rect(px-2,py,6,1,'#d8a85a')
    c.px(px-1,py-1,skin); c.px(px+1,py-1,skin); c.rect(px-1,py-3,1,2,skin); c.rect(px+1,py-3,1,2,skin)
    c.rect(px-1,py-5,3,2,'#2a6ad8'); c.px(px,py-4,'#1a4aa8')
    c.rect(px-1,py-9,3,4,'#ff5a7a'); c.rect(px-1,py-7,3,1,'#ffffff')
    c.rect(px-2,py-9,1,3,skin); c.px(px+2,py-9,skin); c.px(px+3,py-10,skin); c.rect(px+3,py-12,1,2,skin)
    c.rect(px-1,py-12,3,3,skin); c.px(px+1,py-11,'#2a2030'); c.px(px-1,py-11,'#2a2030'); c.px(px+1,py-10,dark)
    c.rect(px-3,py-13,7,1,'#f0c040'); c.rect(px-1,py-15,3,2,'#f0c040'); c.rect(px-1,py-14,3,1,'#d8482a')
    for (x,y) in [(140,sand[140]+8),(78,sand[78]+14),(190,sand[190]+6)]:   # starfish and shells
        c.px(x,y,'#ff8a5a'); c.px(x-1,y,'#ff8a5a'); c.px(x+1,y,'#ff8a5a'); c.px(x,y-1,'#ff8a5a'); c.px(x-1,y+1,'#ff8a5a'); c.px(x+1,y+1,'#ff8a5a')
    title(c,"SUMMER",'#ffc22a','#fff8d0','#0e4a80','#0a3460','#fff6a8'); c.save(OUT+'/sale-summer.png')
def roundtree(c,x,base,rr,cols,r):
    c.rect(x,base-rr,2,rr+1,'#4a2a1c')
    c.circle(x,base-rr-rr//2+1,rr,cols[0]); c.circle(x-1,base-rr-rr//2-1,rr-1,cols[1])
    c.circle(x-rr//3,base-rr-rr//2-rr//3,max(1,rr-3),cols[2],lambda a,b:BAYER[b%4][a%4]<9)
def pumpkin(c,x,y,rr):
    c.circle(x,y,rr,'#c8521a'); c.circle(x-1,y-1,rr-1,'#f07a22')
    for k in (-rr+1,0,rr-1):
        for d in range(-rr+1,rr): 
            if k*k+d*d<=rr*rr: c.px(x+k//2 if k else x,y+d,'#c8521a')
    c.px(x-rr//2-1,y-rr//2,'#ffb05a'); c.rect(x,y-rr-2,1,2,'#3d6a2a'); c.px(x+1,y-rr-2,'#3d6a2a')
def autumn():
    r=random.Random(21); c=C()
    c.grad(0,74,['#3f6fa8','#6f9cc4','#a9c6d4','#e6dcb8','#ffd08a','#ffb060','#f58a4a'])
    c.circle(226,50,13,'#fff0b8'); c.circle(226,50,10,'#fffbe0')
    cloud(c,108,16,30,'#fff3df','#f3cfa6'); cloud(c,20,30,24,'#fff3df','#f3cfa6'); cloud(c,176,26,18,'#ffe6c4','#f0b98a')
    for k,(x,y) in enumerate([(150,40),(155,37),(160,34),(165,37),(170,40),(144,43)]):
        c.px(x,y,'#4a3a4a'); c.px(x-1,y-1,'#4a3a4a'); c.px(x+1,y-1,'#4a3a4a')
    far=ridge(r,58,6,1,0.03,0.08); fill_ridge(c,far,'#b06a4a',cap='#c98458',capd=2)
    pal=[('#a8321e','#d8482a','#f07a4a'),('#c8621a','#f08a22','#ffb84a'),('#b8901a','#e8c02a','#fff07a'),('#8a3a1a','#b85a22','#e08a3a'),('#5a6a2a','#7f8f33','#b0b84a')]
    mid=ridge(r,68,5,1,0.04,0.11)
    for x in range(-2,W+4,5):
        xx=x+r.randrange(-1,2); roundtree(c,xx,mid[max(0,min(W-1,xx))]+3,r.randrange(4,7),r.choice(pal),r)
    fill_ridge(c,[h+2 for h in mid],'#9a5a2a',cap='#c07a30',capd=2)
    for x in range(-4,W+6,9):
        xx=x+r.randrange(-3,4); roundtree(c,xx,mid[max(0,min(W-1,xx))]+11,r.randrange(6,10),r.choice(pal[:4]),r)
    g=ridge(r,83,3,0,0.035,0.09)
    fill_ridge(c,g,'#8a6a22',cap='#c89a2e',capd=2)
    for x in range(W):
        for y in range(g[x]+2,H):
            if BAYER[y%4][x%4]<(y-g[x])*0.9: c.px(x,y,'#6a4a1c')
    # fence
    for x in range(108,W,14):
        y=g[min(W-1,x)]; c.rect(x,y-7,2,9,'#5a3a26'); c.px(x,y-7,'#8a6040')
    for x in range(108,W):
        y=g[x]; 
        if x%14>1 or True: c.px(x,y-5,'#7a5236'); c.px(x,y-2,'#7a5236')
    # big maple
    tx=58; ty=g[tx]+3
    for j in range(36):
        w=6 if j<5 else 4 if j<18 else 3
        off=int(2*math.sin(j*0.1)); c.rect(tx-w//2+off,ty-j,w,1,'#5a3424'); c.px(tx-w//2+off,ty-j,'#3a2018'); c.px(tx-w//2+off+w-1,ty-j,'#7a4a30')
    for (dx,dy,ln,sg) in [(0,-22,18,-1),(1,-25,20,1),(0,-31,12,-1),(1,-18,13,1)]:
        for k in range(ln): c.px(tx+sg*k+dx,ty+dy-int(k*0.55),'#3a2018'); c.px(tx+sg*k+dx,ty+dy-int(k*0.55)+1,'#5a3424')
    blobs=[(-22,-35,10),(-6,-46,12),(13,-41,11),(26,-33,9),(-30,-27,7),(2,-33,9),(19,-50,7),(-15,-52,7),(32,-25,6),(-10,-29,7)]
    for (dx,dy,rr) in blobs: c.circle(tx+dx,ty+dy+2,rr,'#9c2a18')
    for n,(dx,dy,rr) in enumerate(blobs): c.circle(tx+dx,ty+dy,rr,'#e0541e' if n%3 else '#d03a20')
    for n,(dx,dy,rr) in enumerate(blobs): c.circle(tx+dx-2,ty+dy-2,rr-3,'#f8922a' if n%2 else '#ffb83a',lambda a,b:BAYER[b%4][a%4]<10)
    for (dx,dy,rr) in blobs:
        for _ in range(rr): c.px(tx+dx+r.randrange(-rr,rr),ty+dy+r.randrange(-rr,rr-2),r.choice(['#ffe07a','#ffc84a']))
    # leaf pile and scattered leaves on the ground
    for _ in range(150):
        x=int(r.gauss(tx,20)); y=g[max(0,min(W-1,x))]+r.randrange(0,6)-int(4*math.exp(-((x-tx-16)/9)**2))
        c.px(x,y,r.choice(['#e0541e','#f8922a','#ffc84a','#b8321a']))
    for _ in range(60):
        x=r.randrange(W); y=g[x]+r.randrange(2,16); col=r.choice(['#e0541e','#f8922a','#ffc84a','#b8321a']); c.px(x,y,col); c.px(x+1,y,col)
    for _ in range(44):
        x=r.randrange(4,270); y=r.randrange(22,94); col=r.choice(['#e0541e','#f8922a','#ffc84a','#d03a20']); c.px(x,y,col); c.px(x+1,y,col); c.px(x+r.choice([0,1]),y+1,col)
    pumpkin(c,96,g[96]+6,5); pumpkin(c,108,g[108]+8,4); pumpkin(c,22,g[22]+7,4); pumpkin(c,118,g[118]+5,3)
    title(c,"AUTUMN",'#ff9a2a','#fff2c0','#4a1e10','#2a1408','#ffe07a'); c.save(OUT+'/sale-autumn.png')
winter(); spring(); summer(); autumn()
