# table.py: writes src/cx4/table.inc, the 1,024 numbers inside the Cx4. They follow from the formulas in fullsnes
import decimal, math, os
decimal.getcontext().prec = 50
D = decimal.Decimal
PI = D('3.14159265358979323846264338327950288419716939937510')

def sine(x):
    term = total = x; n = 1
    while abs(term) > D(10) ** -45:
        term *= -x * x / ((n + 1) * (n + 2)); n += 2; total += term
    return total

def cosine(x): return sine(PI / 2 - x)

def arcsine(y):
    low, high = D(0), PI / 2
    for _ in range(150):
        middle = (low + high) / 2
        if sine(middle) < y: low = middle
        else: high = middle
    return low

def table():
    angle = [PI * i / 256 for i in range(128)]
    tiny = D(10) ** -30 # The tangent of 45 degrees is exactly 1
    t = [0xFFFFFF] + [0x800000 // i for i in range(1, 256)]
    t += [math.isqrt(i << 40) for i in range(256)]
    t += [int(0x1000000 * sine(a)) for a in angle]
    t += [int(0x800000 * arcsine(D(i) / 128) / (PI / 2)) for i in range(128)]
    t += [int(0x10000 * sine(a) / cosine(a) + tiny) for a in angle]
    t += [min(0xFFFFFF, int(0x1000000 * cosine(a))) for a in angle]
    return t

if __name__ == '__main__':
    t = table()
    out = '// Written by tools/cx4/table.py\n' + ''.join(', '.join('0x%06X' % v for v in t[i:i + 8]) + ',\n' for i in range(0, 1024, 8))
    open(os.path.join(os.path.dirname(__file__), '../../src/cx4/table.inc'), 'w', newline='\n').write(out)
