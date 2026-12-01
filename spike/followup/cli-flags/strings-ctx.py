"""Task 2.1 throwaway: print context around a pattern in the `strings` output of a binary (inspection of strings only; nothing is executed).
Usage: python3 -I strings-ctx.py <strings-file> <regex> <chars-before> <chars-after> <max-hits>"""
import re, sys
f, pat, b, a, n = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4]), int(sys.argv[5])
d = open(f, "r", errors="replace").read()
hits = [m.start() for m in re.finditer(pat, d)]
print("occurrences:", len(hits))
last = -10**9
shown = 0
for p in hits:
    if p - last < (a + b) // 2:
        continue
    last = p
    print("  >", repr(d[max(0, p - b):p + len(pat) + a]))
    shown += 1
    if shown >= n:
        break
