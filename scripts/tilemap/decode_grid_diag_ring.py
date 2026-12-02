# ---
# decode_grid_diag_ring.py
# 用途：解码 GRID_DIAG 构建留下的 EWRAM 环形日志（0x0203E000，128 条 x 24B）。注意：该区与相位表同段，易被覆盖。
# 用法：python scripts/tilemap/decode_grid_diag_ring.py <frame>.ram.bin
# ---
import struct, sys, os
ROOT=r'C:\code\GBA-Rom-Translator'
rampath=sys.argv[1]
ram=open(rampath,'rb').read()
EB=0x02000000
BASE=0x0203E000; RECB=24; RECS=128; SEQP=0x0203F000
def u32(a): return struct.unpack_from('<I',ram,a-EB)[0]
seq=u32(SEQP)
print('seq=',seq)
def rec(k):
    slot=k & (RECS-1)
    off=(BASE-EB)+slot*RECB
    return ram[off:off+RECB]
lo=max(0,seq-RECS)
rows=[]
for k in range(lo,seq):
    r=rec(k)
    tag=r[0]
    if tag==1:
        col=r[6]; rel=r[5]; cx=r[4]; phase=r[3]; t0=r[8]|(r[9]<<8)
        rows.append(('glyph',col,rel,phase,t0,r[1]|(r[2]<<8)))
    elif tag==2:
        t0=r[1]|(r[2]<<8)
        rows.append(('store',None,None,None,t0,None))
for x in rows[-60:]:
    print(x)
