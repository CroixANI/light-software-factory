"""Task 2.1 throwaway: print the whole block of one option from a CLI's help text (stdin).
Usage: <cli> --help | python3 -I help-block.py <long-option>"""
import re, sys
lines = sys.stdin.read().splitlines()
start = re.compile(r"^  (-\w, )?" + re.escape(sys.argv[1]) + r"(?![\w-])")
on = False
for line in lines:
    if on and (re.match(r"^  -", line) or re.match(r"^\S", line)):
        break
    on = on or bool(start.match(line))
    if on:
        print(line.rstrip())
if not on:
    print("(option not found in help:", sys.argv[1] + ")")
