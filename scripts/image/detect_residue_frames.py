# ---
# detect_residue_frames.py
# 用途：批量检测截图是否疑似存在「行尾残段/半字」（启发式，噪声大，需人工读图复核）。
# 用法：python scripts/image/detect_residue_frames.py <translated_dir...>
# ---
import os, sys, glob
from PIL import Image

# 底部消息框文本带（两行 12px）
BANDS = [(122, 138), (138, 154)]
X0, X1 = 12, 228   # 去掉左右边框

def dark_cols(im, y0, y1):
    W = im.width
    cols = [0]*W
    px = im.load()
    for x in range(X0, X1):
        c = 0
        for y in range(y0, y1):
            r, g, b = px[x, y]
            if r+g+b < 360:   # dark-ish glyph
                c += 1
        cols[x] = c
    return cols

def segments(cols, thr=1):
    segs = []
    ins = False
    s = 0
    for x in range(X0, X1):
        on = cols[x] >= thr
        if on and not ins:
            s = x; ins = True
        elif not on and ins:
            segs.append((s, x-1)); ins = False
    if ins: segs.append((s, X1-1))
    # 合并间隔<2的
    merged = []
    for s,e in segs:
        if merged and s - merged[-1][1] <= 2:
            merged[-1] = (merged[-1][0], e)
        else:
            merged.append((s,e))
    return merged

def analyze(path):
    im = Image.open(path).convert('RGB')
    flags = []
    for bi,(y0,y1) in enumerate(BANDS):
        cols = dark_cols(im, y0, y1)
        segs = segments(cols)
        if len(segs) < 2: 
            continue
        widths = [e-s+1 for s,e in segs]
        last = segs[-1]
        # 残尾：最后一个段与前一间隔较大(>=9) 且靠近右半边
        if len(segs) >= 2 and (last[0]-segs[-2][1]) >= 9 and last[0] > 150:
            flags.append((bi,'tail',segs))
        # 缺半：最末段很窄(<=6) 且前面有正常字(>=8)
        if widths[-1] <= 6 and any(w>=8 for w in widths[:-1]):
            flags.append((bi,'half',segs))
    return flags

def scan_dir(d):
    pngs = sorted(glob.glob(d+'/*.png'))
    hit = []
    for p in pngs:
        f = analyze(p)
        kinds = set(k for _,k,_ in f)
        if kinds:
            hit.append((os.path.basename(p), kinds))
    return hit

if __name__ == '__main__':
    for d in sys.argv[1:]:
        hit = scan_dir(d)
        print(f'== {d.split("/")[-3] if len(d.split("/"))>3 else d} : {len(hit)} suspicious frames ==')
        for name,kinds in hit[:12]:
            print('  ',name,sorted(kinds))
