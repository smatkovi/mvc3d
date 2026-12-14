#!/usr/bin/env python3
"""Fügt Basis- (PID 0x1011) und Zusatzansicht (PID 0x1012) einer Blu-ray-3D zu einem
MVC-Annex-B-Strom zusammen – streamend, mit konstantem Speicherbedarf.

Aufruf:
  mvcmerge.py film.ssif              [ausgabe.264|-]   SSIF: beide Ansichten in einer Datei
  mvcmerge.py basis.m2ts zusatz.m2ts [ausgabe.264|-]   zwei getrennte Dateien
Ohne Ausgabe bzw. mit "-" wird nach stdout geschrieben.

Gepaart wird über den PTS; Blu-ray-Trenner (NAL 24) werden entfernt, sonst bleibt alles unverändert.
"""
import re
import sys
from collections import OrderedDict, deque

BASE_PID, DEP_PID = 0x1011, 0x1012
MAX_BASE_WAIT = 1500     # so viele Basisbilder (~1 min) maximal auf ihre Zusatzansicht warten
MAX_DEP_PENDING = 1500
CHUNK = 192 * 8192       # 1,5 MiB pro read()


def pes_units(f, pids):
    """Liefert (pid, pts, nutzdaten) je vollständigem PES-Paket der gewünschten PIDs."""
    cur = {}
    rest = b''
    while True:
        block = f.read(CHUNK)
        if not block:
            break
        d = rest + block
        n = len(d) - len(d) % 192
        rest = d[n:]
        for o in range(0, n, 192):
            if d[o + 4] != 0x47:
                raise SystemExit(f'TS-Sync verloren bei Byte {o}')
            pid = ((d[o + 5] & 0x1f) << 8) | d[o + 6]
            if pid not in pids:
                continue
            afc = (d[o + 7] >> 4) & 3
            i = o + 8
            if afc & 2:
                i += 1 + d[o + 8]
            if not afc & 1 or i >= o + 192:
                continue
            if d[o + 5] & 0x40:          # payload_unit_start: neues PES beginnt
                if pid in cur:
                    yield (pid, *cur[pid])
                flags, hl = d[i + 7], d[i + 8]
                pts = None
                if flags & 0x80:
                    b = d[i + 9:i + 14]
                    pts = ((b[0] >> 1) & 7) << 30 | b[1] << 22 | (b[2] >> 1) << 15 | b[3] << 7 | b[4] >> 1
                cur[pid] = [pts, bytearray(d[i + 9 + hl:o + 192])]
            elif pid in cur:
                cur[pid][1] += d[i:o + 192]
    for pid, (pts, data) in cur.items():
        yield pid, pts, data


def strip24(b):
    """Entfernt NAL-Einheiten vom Typ 24 (Blu-ray-Trenner der Zusatzansicht)."""
    parts = re.split(b'(?=\x00\x00\x01)', bytes(b))
    return b''.join(x for x in parts if not (len(x) > 3 and x.startswith(b'\x00\x00\x01') and (x[3] & 31) == 24))


def merge(sources, out):
    """sources: Iteratoren über (pid, pts, data); bei zwei Quellen ist [0] die Basis, [1] die Zusatzansicht."""
    base_q = deque()             # Basisbilder, die noch auf ihre Zusatzansicht warten
    deps = OrderedDict()         # pts -> Zusatzansicht
    st = dict(base=0, paired=0, unpaired=0, orphans=0)
    alive = [True] * len(sources)

    def pull(k):
        try:
            pid, pts, data = next(sources[k])
        except StopIteration:
            alive[k] = False
            return
        if pid == BASE_PID:
            base_q.append((pts, data))
            st['base'] += 1
        else:
            deps[pts] = data
            if len(deps) > MAX_DEP_PENDING:
                deps.popitem(last=False)
                st['orphans'] += 1

    def emit_ready(force=False):
        dep_source_alive = alive[-1]
        while base_q:
            pts, data = base_q[0]
            if pts in deps:
                out.write(data)
                out.write(strip24(deps.pop(pts)))
                st['paired'] += 1
            elif force or len(base_q) > MAX_BASE_WAIT or not dep_source_alive:
                out.write(data)
                st['unpaired'] += 1
            else:
                break
            base_q.popleft()

    while any(alive):
        if len(sources) == 1:
            pull(0)
        else:   # Basis lesen – außer ein Basisbild wartet noch auf seine Zusatzansicht
            pull(1 if (base_q and alive[1]) or not alive[0] else 0)
        emit_ready()
    emit_ready(force=True)
    st['orphans'] += len(deps)
    return st


def main():
    a = sys.argv[1:]
    ins = [x for x in a if x.lower().endswith(('.m2ts', '.mts', '.ts', '.ssif'))]
    rest = [x for x in a if x not in ins]
    if len(ins) not in (1, 2) or len(rest) > 1:
        sys.exit(__doc__)
    out = sys.stdout.buffer if not rest or rest[0] == '-' else open(rest[0], 'wb')
    files = [open(x, 'rb', buffering=0) for x in ins]
    if len(files) == 1:
        sources = [pes_units(files[0], {BASE_PID, DEP_PID})]
    else:
        sources = [pes_units(files[0], {BASE_PID}), pes_units(files[1], {DEP_PID})]
    try:
        st = merge(sources, out)
        out.flush()
    except BrokenPipeError:      # Player wurde beendet -> leise aufhören
        sys.stderr.close()
        return
    print(f"{st['base']} Basisbilder, {st['paired']} gepaart, {st['unpaired']} ohne Zusatzansicht, "
          f"{st['orphans']} verwaiste Zusatzbilder", file=sys.stderr)


if __name__ == '__main__':
    main()
