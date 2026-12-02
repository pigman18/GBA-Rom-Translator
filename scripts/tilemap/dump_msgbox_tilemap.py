# ---
# dump_msgbox_tilemap.py
# 用途：自动扫出 tm3 底部消息框窗口，dump 其 tilemap rows14-19 全部表项。
# 用法：python scripts/tilemap/dump_msgbox_tilemap.py <frame>
# ---
import struct, sys
ROOT=r'C:\code\GBA-Rom-Translator'
frame=sys.argv[1]
ram=open(frame+'.ram.bin','rb').read()
vram=open(frame+'.vram.bin','rb').read()
rom=open(ROOT+r'\roms\outputs\POKEMON_RUBY_AXVJ00_translated.gba','rb').read()
def u16(b,o): return struct.unpack_from('<H',b,o)[0]
def u32(b,o): return struct.unpack_from('<I',b,o)[0]
# scan EWRAM for windows
win=None
for base,(lo,hi) in [(0x02000000,(0x02000000,0x02040000)),(0x03000000,(0x03000000,0x03008000))]:
    off0 = 0 if base==0x02000000 else 0x40000
    for a in range(lo,hi,4):
        off = off0 + (a-base)
        if off+0x24>len(ram): continue
        b=ram[off:off+0x24]
        tm=b[0x0A]
        if tm!=3: continue
        tpl=u32(b,0x00)
        if not (0x08000000<=tpl<0x0A000000): continue
        cy=b[0x1C]+b[0x1D]
        if cy>=15:
            win=a; break
    if win: break
print('win=0x%08X'%win if win else 'no win')
o=win-0x02000000
tpl=u32(ram,o+0x00)&~1
TB=u16(ram,o+0x16); cy=ram[o+0x1C]+ram[o+0x1D]; cx=ram[o+0x1A]+ram[o+0x1B]
tilemap=u32(rom,tpl-0x08000000+0x10)
print('tpl=0x%08X TB=0x%04X curX=%d curY=%d tilemap=0x%08X'%(tpl,TB,cx,cy,tilemap))
VB=0x06000000
def ent(x,y): return u16(vram,(tilemap-VB)+(y*32+x)*2)
arena0=TB+2; arena1=TB+2+8*62
print('arena[%d,%d)'%(arena0,arena1))
for y in range(14,20):
    vals=[ent(x,y) for x in range(32)]
    print('row%2d'%y, ' '.join('%03X'%v for v in vals))
