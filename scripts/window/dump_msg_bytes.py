# ---
# dump_msg_bytes.py
# 用途：dump 底部消息框窗口的 text 指针与实际字节流（含 F7 汉字/控制码），用于核对译文是否有多余字节。
# 用法：python scripts/window/dump_msg_bytes.py <frame>  # 不带扩展名
# ---
import struct, sys, io, os
ROOT=r'C:\code\GBA-Rom-Translator'
frame=sys.argv[1]
ram=open(frame+'.ram.bin','rb').read()
rom=open(ROOT+r'\roms\outputs\POKEMON_RUBY_AXVJ00_translated.gba','rb').read()
def u16(b,o): return struct.unpack_from('<H',b,o)[0]
def u32(b,o): return struct.unpack_from('<I',b,o)[0]

def read_at(addr,n):
    if 0x02000000<=addr<0x03000000: off=addr-0x02000000; return ram[off:off+n]
    if 0x03000000<=addr<0x03008000: off=0x40000+(addr-0x03000000); return ram[off:off+n]
    if 0x08000000<=addr<0x0A000000: off=addr-0x08000000; return rom[off:off+n]
    return b''

# 找 tm3 底部消息框
win=None
for a in range(0x02000000,0x02040000,4):
    o=a-0x02000000
    if o+0x24>len(ram): break
    b=ram[o:o+0x24]
    if b[0x0A]!=3: continue
    tpl=u32(b,0x00)
    if not (0x08000000<=tpl<0x0A000000): continue
    if b[0x1C]+b[0x1D]>=15:
        win=a; break
print('win=0x%08X'%win)
o=win-0x02000000
tm=ram[o+0x0A]; tb=u16(ram,o+0x16); idx=u16(ram,o+0x14); tptr=u32(ram,o+0x10)
cx=ram[o+0x1A]+ram[o+0x1B]; cy=ram[o+0x1C]+ram[o+0x1D]
print('tm=%d TB=0x%04X idx=%d curX=%d curY=%d textptr=0x%08X'%(tm,tb,idx,cx,cy,tptr))
if tptr:
    data=read_at(tptr,220)
    print('HEX:',data.hex(' '))
    print('BYTES:')
    for i in range(0,min(len(data),220),16):
        chunk=data[i:i+16]
        print('%3d: %s'%(i,' '.join('%02X'%c for c in chunk)))
