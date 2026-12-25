"""How long each alert took, and the longest pause between two checks while the app was closed."""
import sys
lines = [l.split(maxsplit=2) for l in open(sys.argv[1])] + [l.split(maxsplit=2) for l in open(sys.argv[2]) if l[0].isdigit()]
trucks = {int(l[2]): float(l[0]) for l in lines if l[1] == "truck"}
alerts = {l[2].strip(): float(l[0]) for l in lines if l[1] == "alert"}
closed = [float(l[0]) for l in lines if l[1] == "closed"]
opened = [float(l[0]) for l in lines if l[1] == "opened"]
asked = sorted(float(l[0]) for l in lines if l[1] == "asked" and "live-status" in l[2])
for n, at in sorted(trucks.items()):
    got = alerts.get(f"GE-{n + 3:04}")
    where = "closed" if any(c < at and not any(c < o < at for o in opened) for c in closed) else "open"
    print(f"truck {n} ({where}): " + (f"alert after {got - at:.1f} s" if got else "no alert"))
for c in closed:
    end = min([o for o in opened if o > c] or [asked[-1]])
    inside = [t for t in asked if c <= t <= end]
    if len(inside) > 1: print(f"closed for {end - c:.0f} s: {len(inside)} checks, longest pause {max(b - a for a, b in zip(inside, inside[1:])):.1f} s")
still = [(float(l[0]), l[2].strip()) for l in lines if l[1] == "stood"]
print("stood still (seconds after opening, how long):", [(round(a - min(opened), 1), w.split()[-1]) for a, w in still])
print("start:", [(round(float(l[0]) - min(opened), 1), l[1]) for l in lines if l[1] in ("asking", "answered")])
