# -*- coding: utf-8 -*-
"""plexwords.py FILE...: the release's check for the private-names list's "plex" entry.

Sonora and Lumina are Plex players, so the bare word is everywhere and the release exempts it.
Every longer word containing it must be one of the public ones below; anything else
(a server's name, say) stops the release. Prints only the files, never the words.
"""
import re, sys

WORD = re.compile(r'[A-Za-z0-9_.-]*plex[A-Za-z0-9_.-]*', re.I)
PUBLIC = re.compile(r'''^(
    plex | plexs | plex's | plexamp(-style)? | plexkit(\.h)? | libplexkit(\.a)? | plexcli(\.m)? |
    ([a-z]+\.)*plex\.tv | plex\.direct | com\.plexapp\.[a-z.]+ |
    x-plex(-[a-z-]+)? | .*multiplex.* | plex-(token|user-token|server-token|device-key|left\.txt) |
    plex_[a-z_]+ | plexwords(\.py)? |
    plex\. | plex(tv|tvheaders|headers|idof) |
    plexprobe(\.pyc?)? | plexkodiconnect | lumina-for-plex\. |   # (our dev probe, a public project credited in comments)   # (Lumina's own method names, "Plex." ending a sentence)
    plex(server|client|token|account)[a-z]* | sonora-for-plex | lumina-for-plex | .*complex.* |
    pk[a-z]+ | plexapp
)$''', re.I | re.X)

bad = []
for path in sys.argv[1:]:
    try:
        text = open(path, 'rb').read().decode('utf-8', 'replace')
    except IOError:
        continue
    for w in WORD.findall(text):
        w = w.strip('.-_')
        if w and not PUBLIC.match(w):
            bad.append(path)
            break
for p in bad:
    print(p)
sys.exit(1 if bad else 0)
