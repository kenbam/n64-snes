#!/usr/bin/env python3
"""moved.py OLD.elf NEW.elf: lists the places from which functions and tables lie at other addresses than before.

The caches of the N64 are direct mapped. Code or data that moves can push other hot parts out and cost several
percent, so a change should leave everything in front of the new code where it was.
"""
import pathlib, sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / 'scripts'))
from linked_cpu_regression import load_elf

old, new = (load_elf(path)[1] for path in sys.argv[1:3])
last = 0
for name, address in sorted(old.items(), key=lambda item: item[1]):
    if name in new and 0x80000000 <= address < 0x80800000:
        if new[name] - address != last:
            last = new[name] - address
            print(f'{address:08x} {name}: {last:+} bytes')
