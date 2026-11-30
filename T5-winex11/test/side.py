# Samples two points of the T5 *test* window: inside the canvas (should be green) and in the "sidebar" (should be red).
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
time.sleep(6)
def cls(x,y):
    p=win.get_image(x,y,1,1,X.ZPixmap,0xffffffff).data; b,g,r=p[0],p[1],p[2]
    return 'green' if g>200 and r<60 else 'red' if r>200 and g<60 else 'gray' if abs(r-g)<20 and 60<r<200 else 'other'
canvas={}; side={}; end=time.time()+4
while time.time()<end:
    a=cls(200,150); b=cls(330,150)
    canvas[a]=canvas.get(a,0)+1; side[b]=side.get(b,0)+1; time.sleep(0.004)
print("canvas", canvas, "sidebar", side)
