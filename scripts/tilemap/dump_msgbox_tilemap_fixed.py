# ---
# dump_msgbox_tilemap_fixed.py
# 用途：同 dump_msgbox_tilemap，但窗口地址写死为 0x0202E5DC（野外消息框实测地址）。
# 用法：python scripts/tilemap/dump_msgbox_tilemap_fixed.py <frame>
# ---
import struct, sys, io
ROOT=r'C:\code\GBA-Rom-Translator'
rom=open(ROOT+r'\roms\outputs\POKEMON_RUBY_AXVJ00_translated.gba','rb').read()
def u32(b,o): return struct.unpack_from('<I',b,o)[0]
def u16(b,o): return struct.unpack_from('<H',b,o)[0]
TPL=0x081BB46C
off=TPL-0x08000000
tiledata=u32(rom,off+0x0C)
tilemap =u32(rom,off+0x10)
print('TPL tiledata=0x%08X tilemap=0x%08X'%(tiledata,tilemap))
frame=sys.argv[1] if len(sys.argv)>1 else ROOT+r'\work\POKEMON_RUBY_AXVJ00\bot\mauville_city_boy\20261202T124637_002419\translated\023'
vram=open(frame+'.vram.bin','rb').read()
ram=open(frame+'.ram.bin','rb').read()
VB=0x06000000
def tmap_entry(x,y):
    o=(tilemap-VB) + (y*32+x)*2
    return u16(vram,o)
# window fields: find message window win in ram to get TB, curY
def u16r(a): return u16(ram, a-0x02000000) if 0x02000000<=a<0x03000000 else None
win=0x0202E5DC
def rb(o): return ram[win-0x02000000+o]
TB=u16(ram,win-0x02000000+0x16); cx=rb(0x1A)+rb(0x1B); cy=rb(0x1C)+rb(0x1D)
print('win TB=0x%04X curX=%d curY=%d'%(TB,cx,cy))
arena0=TB+2; arena1=TB+2+8*62
print('arena tiles [%d,%d)'%(arena0,arena1))
print('=== tilemap rows 13..19 (val, mark * if in arena) ===')
for y in range(13,20):
    row=''
    marks=[]
    for x in range(0,32):
        v=tmap_entry(x,y)
        t=v&0x3FF
        if v==0: ch=' .'
        elif arena0<=t<arena1: ch='%2X'%0  # placeholder mark
        else: ch='  '
        row+=(' *' if (arena0<=t<arena1 and v!=0) else ' .')
        marks.append(v)
    print('row%2d'%y, ' '.join('%03X'%marks[x] for x in range(0,32)))
