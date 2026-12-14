# Extrahiert den Elementarstrom einer PID aus einer Blu-ray-.m2ts (192-Byte-Pakete)
import sys
src, pid_want, dst = sys.argv[1], int(sys.argv[2], 0), sys.argv[3]
d = open(src, 'rb').read()
out = bytearray(); started = False
for o in range(0, len(d) - 191, 192):
    p = d[o+4:o+192]
    if p[0] != 0x47: sys.exit(f'sync lost at {o}')
    pid = ((p[1] & 0x1f) << 8) | p[2]
    if pid != pid_want: continue
    pusi = p[1] & 0x40; afc = (p[3] >> 4) & 3
    i = 4
    if afc & 2: i += 1 + p[4]
    if not afc & 1: continue
    pl = p[i:]
    if pusi:
        hl = pl[8]; pl = pl[9+hl:]; started = True
    if started: out += pl
open(dst, 'wb').write(out)
print(dst, len(out), 'bytes')
