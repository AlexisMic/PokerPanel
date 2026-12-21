# Gera os SVGs do ícone do PokerPanel. Uso: python3 generate_svg.py <ios|ios-dark|ios-tinted|mac> > out.svg
import math, sys
def chip(cx, cy, R, mono=False):
    # colors
    ring = "#F4F1E8" if not mono else "#FFFFFF"
    stripe = "#C8102E" if not mono else "#9A9A9A"
    inner = "url(#innerG)" if not mono else "#5A5A5A"
    gold = "url(#goldG)" if not mono else "#FFFFFF"
    s = []
    s.append(f'<circle cx="{cx}" cy="{cy}" r="{R}" fill="{ring}"/>')
    # 8 edge inserts
    for i in range(8):
        a0 = math.radians(i*45 - 11)
        a1 = math.radians(i*45 + 11)
        r0, r1 = R*0.70, R
        pts = [(cx+r1*math.cos(a0), cy+r1*math.sin(a0)),(cx+r1*math.cos(a1), cy+r1*math.sin(a1)),(cx+r0*math.cos(a1), cy+r0*math.sin(a1)),(cx+r0*math.cos(a0), cy+r0*math.sin(a0))]
        d = f'M{pts[0][0]:.1f},{pts[0][1]:.1f} A{r1},{r1} 0 0 1 {pts[1][0]:.1f},{pts[1][1]:.1f} L{pts[2][0]:.1f},{pts[2][1]:.1f} A{r0},{r0} 0 0 0 {pts[3][0]:.1f},{pts[3][1]:.1f} Z'
        s.append(f'<path d="{d}" fill="{stripe}"/>')
    s.append(f'<circle cx="{cx}" cy="{cy}" r="{R*0.66}" fill="{ring}"/>')
    s.append(f'<circle cx="{cx}" cy="{cy}" r="{R*0.60}" fill="{inner}"/>')
    # dashed inner ring
    s.append(f'<circle cx="{cx}" cy="{cy}" r="{R*0.55}" fill="none" stroke="{ring}" stroke-opacity="0.35" stroke-width="{R*0.018}" stroke-dasharray="{R*0.06} {R*0.045}"/>')
    # rising chart: 3 bars + trend line with arrow
    u = R*0.6
    bw = u*0.25
    base = cy + u*0.52
    xs = [cx - u*0.46, cx - u*0.125, cx + u*0.21]
    hs = [u*0.36, u*0.62, u*0.90]
    for x,h in zip(xs,hs):
        s.append(f'<rect x="{x:.1f}" y="{base-h:.1f}" width="{bw:.1f}" height="{h:.1f}" rx="{bw*0.18:.1f}" fill="{ring}" fill-opacity="{0.92 if not mono else 0.75}"/>')
    # trend line
    p = [(x+bw/2, base-h-u*0.16) for x,h in zip(xs,hs)]
    p = [(cx-u*0.62, p[0][1]+u*0.10)] + p
    p[-1] = (p[-1][0]+u*0.10, p[-1][1]-u*0.04)
    d = "M" + " L".join(f"{x:.1f},{y:.1f}" for x,y in p)
    sw = u*0.085
    s.append(f'<path d="{d}" fill="none" stroke="{gold}" stroke-width="{sw:.1f}" stroke-linecap="round" stroke-linejoin="round"/>')
    # arrow head
    ax, ay = p[-1]
    ang = math.atan2(p[-1][1]-p[-2][1], p[-1][0]-p[-2][0])
    L = u*0.26
    tip = (ax + math.cos(ang)*L*0.35, ay + math.sin(ang)*L*0.35)
    l = (tip[0] - L*math.cos(ang-0.5), tip[1] - L*math.sin(ang-0.5))
    r = (tip[0] - L*math.cos(ang+0.5), tip[1] - L*math.sin(ang+0.5))
    s.append(f'<path d="M{tip[0]:.1f},{tip[1]:.1f} L{l[0]:.1f},{l[1]:.1f} L{r[0]:.1f},{r[1]:.1f} Z" fill="{gold}" stroke="{gold}" stroke-width="{sw*0.5:.1f}" stroke-linejoin="round"/>')
    return "\n".join(s)

DEFS = '''<defs>
<radialGradient id="bgG" cx="50%" cy="35%" r="75%"><stop offset="0" stop-color="#17774C"/><stop offset="0.6" stop-color="#0B4A2F"/><stop offset="1" stop-color="#05261A"/></radialGradient>
<radialGradient id="bgD" cx="50%" cy="35%" r="75%"><stop offset="0" stop-color="#16251E"/><stop offset="1" stop-color="#050A08"/></radialGradient>
<radialGradient id="innerG" cx="50%" cy="40%" r="65%"><stop offset="0" stop-color="#136B44"/><stop offset="1" stop-color="#073821"/></radialGradient>
<linearGradient id="goldG" x1="0" y1="1" x2="1" y2="0"><stop offset="0" stop-color="#E9B949"/><stop offset="1" stop-color="#FFE08A"/></linearGradient>
<filter id="sh" x="-20%" y="-20%" width="140%" height="140%"><feDropShadow dx="0" dy="14" stdDeviation="16" flood-color="#000" flood-opacity="0.45"/></filter>
<filter id="macsh" x="-10%" y="-10%" width="120%" height="125%"><feDropShadow dx="0" dy="10" stdDeviation="10" flood-color="#000" flood-opacity="0.35"/></filter>
</defs>'''

def svg(body): return f'<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">{DEFS}{body}</svg>'

variant = sys.argv[1]
if variant == "ios":
    print(svg(f'<rect width="1024" height="1024" fill="url(#bgG)"/><g filter="url(#sh)">{chip(512,512,370)}</g>'))
elif variant == "ios-dark":
    print(svg(f'<rect width="1024" height="1024" fill="url(#bgD)"/><g filter="url(#sh)">{chip(512,512,370)}</g>'))
elif variant == "ios-tinted":
    print(svg(f'<rect width="1024" height="1024" fill="#000"/>{chip(512,512,370,mono=True)}'))
elif variant == "mac":
    # Apple macOS grid: 824x824 body, corner radius ~185, centered, slight shadow
    print(svg(f'<g filter="url(#macsh)"><rect x="100" y="100" width="824" height="824" rx="185" fill="url(#bgG)"/></g><g filter="url(#sh)">{chip(512,512,300)}</g>'))
