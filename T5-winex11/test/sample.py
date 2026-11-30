# Samples pixels of the T5 *test* window only (never RuneLite/RuneMod).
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
    return None
win = None; t0 = time.time()
while not win and time.time() - t0 < 90:
    win = find(root); time.sleep(0.3)
if not win: print("window not found"); sys.exit(1)
# Wine's whole_window may be a child of the WM frame; pick deepest window that holds the client area
def wine_whole(w):
    return w
time.sleep(float(sys.argv[1]) if len(sys.argv) > 1 else 6)
counts = {}
end = time.time() + 4
g = win.get_geometry()
while time.time() < end:
    try:
        img = win.get_image(200, 150, 1, 1, X.ZPixmap, 0xffffffff)
        px = img.data[:4]; b, gr, r = px[0], px[1], px[2]
        key = 'green' if gr > 200 and r < 50 else 'red' if r > 200 and gr < 50 else 'black' if r < 20 and gr < 20 and b < 20 else 'other(%d,%d,%d)' % (r, gr, b)
        counts[key] = counts.get(key, 0) + 1
    except Exception as e:
        counts['err'] = counts.get('err', 0) + 1
    time.sleep(0.004)
print("geometry", g.width, g.height, "samples", counts)
