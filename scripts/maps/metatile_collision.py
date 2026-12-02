# ---
# metatile_collision.py
# 用途：解析 map.bin + tileset metatile_attributes，打印指定坐标周边是否可走（MAPGRID_COLLISION_MASK）。
# 用法：python scripts/maps/metatile_collision.py
# ---
import io,re,glob,json,struct,os
R=r'C:\code\GBA-Rom-Translator'
# collision mask/shift
mask=shift=None
for p in glob.glob(R+r'\tools\pokeruby\include\**\*.h',recursive=True):
    s=io.open(p,encoding='utf-8',errors='replace').read()
    m=re.search(r'#define\s+MAPGRID_COLLISION_MASK\s+(0x[0-9A-Fa-f]+)',s)
    m2=re.search(r'#define\s+MAPGRID_COLLISION_SHIFT\s+(\d+)',s)
    if m: mask=int(m.group(1),16)
    if m2: shift=int(m2.group(1))
print('mask',mask,'shift',shift)
LAY=R+r'\tools\pokeruby\data\layouts'
lay=json.load(open(LAY+r'\layouts.json',encoding='utf-8'))
layouts = lay if isinstance(lay,list) else lay.get('layouts',[])
target=None
for x in layouts:
    if x.get('id')=='LAYOUT_MAUVILLE_CITY': target=x
print('layout',target)
mapbin=open(LAY+r'\MauvilleCity\map.bin','rb').read()
W,H=target.get('width'),target.get('height')
print('W,H',W,H,'bytes',len(mapbin))
def attr_table(name):
    p=R+r'\tools\pokeruby\data\tilesets\%s\metatile_attributes.bin'%name
    if not os.path.exists(p): return None
    b=open(p,'rb').read()
    return [struct.unpack_from('<H',b,i*2)[0] for i in range(len(b)//2)]
prim=attr_table(target.get('primary_tileset'))
sec=attr_table(target.get('secondary_tileset'))
print('prim',len(prim) if prim else None,'sec',len(sec) if sec else None)
def collide(x,y):
    mid=struct.unpack_from('<H',mapbin,(y*W+x)*2)[0]
    if mid<0x200:
        a=prim[mid] if prim and mid<len(prim) else 0
    else:
        j=mid-0x200; a=sec[j] if sec and j<len(sec) else 0
    return (a & mask)>>shift
# print walkable around maniac(14,11) and boy(29,16)
for name,(cx,cy) in [('maniac',(14,11)),('boy',(29,16)),('woman',(18,6)),('schoolkid',(17,14))]:
    print('==',name,(cx,cy))
    for y in range(cy-1,cy+2):
        row=''
        for x in range(cx-1,cx+2):
            row+= ('#' if collide(x,y) else '.')
        print('  ',row)