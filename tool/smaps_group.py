#!/usr/bin/env python3
# Two /proc/<pid>/smaps snapshots (tool/smaps_watch.sh) compared by kind of
# memory: glibc main heap and arenas, thread stacks, the Dart heap and
# profiler, GPU mappings, libraries, other anonymous (docs/MEMORY.md §4.4).
#
#   tool/smaps_group.py <before.smaps> <after.smaps>
import re, sys, collections
def parse(path):
    groups = collections.Counter(); maps = []
    cur = None
    for line in open(path):
        m = re.match(r'^([0-9a-f]+)-([0-9a-f]+) (\S+) \S+ \S+ \S+\s*(.*)$', line)
        if m:
            start, end, perms, name = int(m[1],16), int(m[2],16), m[3], m[4].strip()
            cur = {'size': (end-start)//1024, 'perms': perms, 'name': name, 'start': start}
            maps.append(cur); continue
        k = re.match(r'^(Rss|Anonymous):\s+(\d+) kB', line)
        if k and cur is not None: cur[k[1]] = int(k[2])
    # classify
    for i, mp in enumerate(maps):
        n = mp['name']; rss = mp.get('Rss', 0); anon = mp.get('Anonymous', 0)
        prev = maps[i-1] if i else None
        if n == '[heap]': g = 'glibc main heap'
        elif n.startswith('[stack'): g = 'main stack'
        elif n.startswith('/dev/nvidia') or 'dri' in n: g = 'GPU mappings'
        elif n.startswith('/') and '.so' in n: g = 'libraries' if not anon else 'libraries (anon/relro)'
        elif n.startswith('/'): g = 'files'
        elif n.startswith('[anon:') : g = n
        elif n.startswith('['): g = n
        elif n.startswith('memfd') or 'SYSV' in n: g = 'shared memory'
        else:
            # unnamed anonymous: an arena is 64 MB aligned (HEAP_MAX), a thread stack follows a guard page
            if mp['start'] % (64*1024*1024) == 0 or (prev and prev['name']=='' and prev['perms']=='---p' and (prev['start']+prev['size']*1024) == mp['start'] and prev['start'] % (64*1024*1024)==0):
                g = 'glibc arenas'
            elif prev and prev['perms'] == '---p' and prev['size'] <= 64 and prev['name']=='':
                g = 'thread stacks'
            else:
                g = 'other anonymous'
        groups[(g,'rss')] += rss; groups[(g,'anon')] += anon
    return groups
a, b = parse(sys.argv[1]), parse(sys.argv[2])
names = sorted({g for g,_ in list(a)+list(b)}, key=lambda g: -(b[(g,'rss')]-a[(g,'rss')]))
print(f"{'MB':28} {'rss A':>7} {'rss B':>7} {'diff':>6} {'anon diff':>9}")
for g in names:
    ra, rb = a[(g,'rss')]/1024, b[(g,'rss')]/1024
    ad = (b[(g,'anon')]-a[(g,'anon')])/1024
    if abs(rb-ra) < 0.5 and abs(ad) < 0.5 and rb < 1: continue
    print(f"{g[:28]:28} {ra:7.1f} {rb:7.1f} {rb-ra:+6.1f} {ad:+9.1f}")
tot = lambda x,k: sum(v for (g,kk),v in x.items() if kk==k)/1024
print(f"{'TOTAL':28} {tot(a,'rss'):7.1f} {tot(b,'rss'):7.1f} {tot(b,'rss')-tot(a,'rss'):+6.1f} {tot(b,'anon')-tot(a,'anon'):+9.1f}")
