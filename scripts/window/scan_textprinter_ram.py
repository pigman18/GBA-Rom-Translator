# ---
# scan_textprinter_ram.py
# 用途：从 bot 采到的 <frame>.ram.bin 里扫描 TextPrinter（Window）结构，按 textMode/模板/光标行过滤并 dump 字段与文本。
# 用法：python scripts/window/scan_textprinter_ram.py <frame>.ram.bin <rom.gba> <目标子串|-> [tpl_hex]
# ---
import sys, os, struct, glob, io
try:
    sys.stdout.reconfigure(encoding='utf-8', errors='replace')
except Exception:
    pass

ROOT = r'C:\code\GBA-Rom-Translator'

def load_charmap():
    rev = {}
    p = os.path.join(ROOT, 'configs', 'POKEMON_RUBY_AXVJ00', 'charmap.txt')
    for line in io.open(p, encoding='utf-8', errors='replace'):
        line = line.rstrip('\n')
        if '=' not in line: continue
        code, ch = line.split('=', 1)
        try: c = int(code, 16)
        except: continue
        if len(ch) == 1:
            rev[c] = ch
    return rev

REV = load_charmap()

def decode_stream(data):
    out = []
    i = 0
    while i < len(data):
        b = data[i]
        if b == 0xFF:
            break
        if b == 0xF7 and i + 3 < len(data) and data[i+1] == 0:
            code = (data[i+2] << 8) | data[i+3]
            out.append(REV.get(code, '?'))
            i += 4
        else:
            out.append(REV.get(b, '.' if b == 0 else chr(b) if 32 <= b < 127 else '?') )
            i += 1
    return ''.join(out)

def read_ram(rampath):
    return open(rampath, 'rb').read()

def read_bytes_at(ram, rom, addr, n=80):
    if 0x02000000 <= addr < 0x03000000:
        off = addr - 0x02000000
        if off + n <= 0x40000:
            return ram[off:off+n]
    elif 0x03000000 <= addr < 0x03008000:
        off = 0x40000 + (addr - 0x03000000)
        if off + n <= len(ram):
            return ram[off:off+n]
    elif 0x08000000 <= addr < 0x0A000000:
        off = addr - 0x08000000
        if off + n <= len(rom):
            return rom[off:off+n]
    return b''

def u16(b, o): return b[o] | (b[o+1] << 8)
def u32(b, o): return b[o] | (b[o+1] << 8) | (b[o+2] << 16) | (b[o+3] << 24)

def scan(rampath, rompath, target):
    ram = read_ram(rampath)
    rom = open(rompath, 'rb').read()
    hits = []
    # EWRAM 0x02000000..0x02040000 ; IWRAM 0x03000000..0x03007FFF
    regions = [(0x02000000, 0x02040000, 0), (0x03000000, 0x03008000, 0x40000)]
    for base, end, baseoff in regions:
        for addr in range(base, end, 4):
            off = baseoff + (addr - base)
            if off + 0x24 > len(ram): continue
            b = ram[off:off+0x24]
            tm = b[0x0A]
            if tm > 3: continue
            st = u16(b, 0x04)
            if st > 15: continue
            tpl = u32(b, 0x00)
            if not (0x08000000 <= tpl < 0x0A000000): continue
            tb = u16(b, 0x16)
            if tb == 0 or tb > 0x1F0: continue
            if b[0x1C] >= 32 or b[0x1D] > 4: continue
            tptr = u32(b, 0x10)
            if not (0x08000000 <= tptr < 0x0A000000 or 0x02000000 <= tptr < 0x03008000): continue
            data = read_bytes_at(ram, rom, tptr, 80)
            if not data: continue
            s = decode_stream(data)
            if target and target not in s: continue
            hits.append(dict(win=addr, tm=tm, fn=b[0x0B], state=u16(b,0x04), tpl=tpl, tb=tb,
                             cx=b[0x1A], ctx=b[0x1B], cy=b[0x1C], cty=b[0x1D],
                             idx=u16(b,0x14), tptr=tptr, s=s[:50]))
    return hits

if __name__ == '__main__':
    rampath, rompath, target = sys.argv[1], sys.argv[2], sys.argv[3]
    if target == '-': target = ''
    tplf = int(sys.argv[4], 16) if len(sys.argv) > 4 and sys.argv[4] else None
    hits = scan(rampath, rompath, target if target else None)
    if tplf is not None:
        hits = [h for h in hits if h['tpl'] == tplf]
    print(f'== {os.path.basename(rampath)} target={target!r} hits={len(hits)}')
    seen = set()
    for h in hits:
        key = (h['win'], h['tpl'], h['tm'], h['tb'])
        if key in seen: continue
        seen.add(key)
        print(f"  win=0x{h['win']:08X} tm={h['tm']} fn={h['fn']} st={h['state']} TPL=0x{h['tpl']:08X} TB=0x{h['tb']:04X} curX={h['cx']}+{h['ctx']} curY={h['cy']}+{h['cty']} idx={h['idx']} ptr=0x{h['tptr']:08X}")
        print(f"     text={h['s']!r}")
