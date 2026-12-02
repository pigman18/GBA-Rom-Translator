# ---
# dump_tilemap_seq.py
# 用途：连续多帧 dump 指定列范围（默认 row15/16/17 x17..26），用于看残留是何时写入的。
# 用法：python scripts/tilemap/dump_tilemap_seq.py <translated_dir> <frame...>
# ---
import struct, sys, glob, os
ROOT=r'C:\code\GBA-Rom-Translator'
d=sys.argv[1]
rom=open(ROOT+r'\roms\outputs\POKEMON_RUBY_AXVJ00_translated.gba','rb').read()
def u16(b,o): return struct.unpack_from('<H',b,o)[0]
def u32(b,o): return struct.unpack_from('<I',b,o)[0]
for fr in sys.argv[2:]:
    f=os.path.join(d,fr)
    if not os.path.exists(f+'.ram.bin'):
        print(fr,'no ram'); continue
    ram=open(f+'.ram.bin','rb').read(); vram=open(f+'.vram.bin','rb').read()
    win=None
    for a in range(0x02000000,0x02040000,4):
        o=a-0x02000000
        if o+0x24>len(ram): break
        b=ram[o:o+0x24]
        if b[0x0A]!=3: continue
        tpl=u32(b,0x00)
        if not (0x08000000<=tpl<0x0A000000): continue
        if b[0x1C]+b[0x1D]>=15: win=a; break
    if not win: print(fr,'no win'); continue
    o=win-0x02000000
    tb=u16(ram,o+0x16); cx=ram[o+0x1A]; ctx=ram[o+0x1B]; cy=ram[o+0x1C]; cty=ram[o+0x1D]
    idx=u16(ram,o+0x14); st=u16(ram,o+4)
    tpl=u32(ram,o+0x00)&~1
    tilemap=u32(rom,tpl-0x08000000+0x10)
    VB=0x06000000
    def ent(x,y): return u16(vram,(tilemap-VB)+(y*32+x)*2)
    r15=[ent(x,15) for x in range(17,27)]
    r16=[ent(x,16) for x in range(17,27)]
    print('%s idx=%3d st=%d cx=%d ctx=%d cy=%d cty=%d'%(fr,idx,st,cx,ctx,cy,cty))
    print('   row15[17..26]:',' '.join('%03X'%v for v in r15))
    print('   row16[17..26]:',' '.join('%03X'%v for v in r16))