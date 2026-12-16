# Draws assets/AppIcon.png (Fetchmark logo: a bookmark with a play button). Needs Pillow and NumPy.
#   python3 scripts/make-icon.py assets/AppIcon.png
import sys
from PIL import Image, ImageDraw, ImageFilter, ImageChops
K=4; S=1024*K
import numpy as np
def grad(size, stops):
    w,h=size
    y,x=np.mgrid[0:h,0:w].astype(np.float32)
    t=(x/w*0.55+y/h*0.45)
    out=np.zeros((h,w,3),np.float32)
    for j in range(len(stops)-1):
        t0,c0=stops[j]; t1,c1=stops[j+1]
        u=np.clip((t-t0)/(t1-t0),0,1)[...,None]
        sel=((t>=t0)&(t<=t1))[...,None]
        out=np.where(sel,np.array(c0)+(np.array(c1)-np.array(c0))*u,out)
    return Image.fromarray(out.astype(np.uint8),"RGB")
stops=[(0,(91,33,182)),(0.5,(219,39,119)),(1,(249,115,22))]
bg=grad((S,S),stops)
m=100*K; R=185*K
mask=Image.new("L",(S,S),0); ImageDraw.Draw(mask).rounded_rectangle([m,m,S-m,S-m],radius=R,fill=255)
icon=Image.new("RGBA",(S,S),(0,0,0,0))
sh=Image.new("RGBA",(S,S),(0,0,0,0)); ImageDraw.Draw(sh).rounded_rectangle([m,m+16*K,S-m,S-m+16*K],radius=R,fill=(40,0,40,110))
icon.alpha_composite(sh.filter(ImageFilter.GaussianBlur(24*K)))
icon.paste(bg,(0,0),mask)
# soft top highlight
hl=Image.new("L",(S,S),0); ImageDraw.Draw(hl).ellipse([m-200*K,m-520*K,S-m+200*K,S//2-40*K],fill=28)
hl=ImageChops.multiply(hl.filter(ImageFilter.GaussianBlur(60*K)),mask)
icon.alpha_composite(Image.merge("RGBA",(Image.new("L",(S,S),255),)*3+(hl,)))
# bookmark ribbon with a downward notch
bw,bh=400*K,500*K; cx=S//2; top=262*K; r=64*K; notch=120*K
x0,x1=cx-bw//2,cx+bw//2; y1=top+bh
rib=Image.new("L",(S,S),0); d=ImageDraw.Draw(rib)
d.rounded_rectangle([x0,top,x1,y1+r],radius=r,fill=255)
d.polygon([(x0-2,y1-notch*0+0),(x0-2,y1+r+10),(x1+2,y1+r+10),(x1+2,y1)],fill=0)
d.polygon([(x0-2,y1+2),(cx,y1-notch),(x1+2,y1+2)],fill=0)
# shadow for ribbon
rs=Image.new("RGBA",(S,S),(60,0,40,0)); rs.putalpha(rib.point(lambda v:int(v*0.35)))
rs=rs.filter(ImageFilter.GaussianBlur(18*K)); rs=ImageChops.offset(rs,0,14*K)
icon.alpha_composite(rs)
white=Image.new("RGBA",(S,S),(255,255,255,255)); white.putalpha(rib)
icon.alpha_composite(white)
# play triangle in the gradient, inside the ribbon
tri=Image.new("L",(S,S),0); ty=top+215*K; th=190*K
ImageDraw.Draw(tri).polygon([(cx-70*K,ty-th//2),(cx-70*K,ty+th//2),(cx+100*K,ty)],fill=255)
ins=grad((S,S),stops).convert("RGBA"); ins.putalpha(tri)
icon.alpha_composite(ins)
out=icon.resize((1024,1024),Image.LANCZOS)
out.save(sys.argv[1])
