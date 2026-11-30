# One capture of the T5 *test* window: checks the green child sits inside the blue frame (4px border).
import sys, time
from Xlib import display, X
d = display.Display(); root = d.screen().root
def find(w):
    try:
        n = w.get_wm_name()
        if n and 'T5 onscreen-child test' in str(n): return w
    except Exception: pass
    try: kids = w.query_tree().children
    except Exception: return None
    for c in kids:
        r = find(c)
        if r: return r
win=None; t0=time.time()
while not win and time.time()-t0<90: win=find(root); time.sleep(0.3)
time.sleep(7)
g=win.get_geometry(); img=win.get_image(0,0,g.width,g.height,X.ZPixmap,0xffffffff).data
def px(x,y):
    i=(y*g.width+x)*4; b,gr,r=img[i],img[i+1],img[i+2]
    return 'G' if gr>200 and r<60 and b<60 else 'B' if b>200 and r<60 and gr<60 else 'R' if r>200 and gr<60 else '.'
col=200; s=''.join(px(col,y) for y in range(g.height)); row=150; t=''.join(px(x,row) for x in range(g.width))
print("geometry",g.width,g.height)
print("blue top y",s.find('B'),"green top y",s.find('G'),"green bottom y",s.rfind('G'),"blue bottom y",s.rfind('B'))
print("blue left x",t.find('B'),"green left x",t.find('G'),"green right x",t.rfind('G'),"blue right x",t.rfind('B'))
