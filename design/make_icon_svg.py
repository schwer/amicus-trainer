"""Generates design/AppIcon.svg: a hologram opponent over the robot, a real player on the near side.

    python3 design/make_icon_svg.py design/AppIcon.svg
    rsvg-convert -w 1024 -h 1024 -b '#05040f' design/AppIcon.svg \
        -o App/Assets.xcassets/AppIcon.appiconset/AppIcon.png
"""
import math
import sys

S = 1024


# ---------------------------------------------------------------- geometry helpers

def catmull_rom_closed(pts, tension=0.5):
    """Smooth closed path through pts."""
    n = len(pts)
    d = f"M{pts[0][0]:.1f},{pts[0][1]:.1f}"
    for i in range(n):
        p0, p1, p2, p3 = pts[i - 1], pts[i], pts[(i + 1) % n], pts[(i + 2) % n]
        c1 = (p1[0] + (p2[0] - p0[0]) * tension / 3, p1[1] + (p2[1] - p0[1]) * tension / 3)
        c2 = (p2[0] - (p3[0] - p1[0]) * tension / 3, p2[1] - (p3[1] - p1[1]) * tension / 3)
        d += f" C{c1[0]:.1f},{c1[1]:.1f} {c2[0]:.1f},{c2[1]:.1f} {p2[0]:.1f},{p2[1]:.1f}"
    return d + " Z"


def catmull_rom_open(pts, tension=0.5):
    d = f"M{pts[0][0]:.1f},{pts[0][1]:.1f}"
    for i in range(len(pts) - 1):
        p0 = pts[max(i - 1, 0)]
        p1, p2 = pts[i], pts[i + 1]
        p3 = pts[min(i + 2, len(pts) - 1)]
        c1 = (p1[0] + (p2[0] - p0[0]) * tension / 3, p1[1] + (p2[1] - p0[1]) * tension / 3)
        c2 = (p2[0] - (p3[0] - p1[0]) * tension / 3, p2[1] - (p3[1] - p1[1]) * tension / 3)
        d += f" C{c1[0]:.1f},{c1[1]:.1f} {c2[0]:.1f},{c2[1]:.1f} {p2[0]:.1f},{p2[1]:.1f}"
    return d


def lerp(a, b, t):
    return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)


def limb_outline(a, b, profile, t0=0.0, t1=1.0, cap_start=True, cap_end=True, n=10):
    """Organic outline of a limb segment from a to b. profile(t) gives the radius at t (0..1)."""
    dx, dy = b[0] - a[0], b[1] - a[1]
    length = math.hypot(dx, dy) or 1
    ux, uy = dx / length, dy / length
    nx, ny = -uy, ux
    ts = [t0 + (t1 - t0) * i / n for i in range(n + 1)]
    left = [(a[0] + dx * t + nx * profile(t), a[1] + dy * t + ny * profile(t)) for t in ts]
    right = [(a[0] + dx * t - nx * profile(t), a[1] + dy * t - ny * profile(t)) for t in ts]
    pts = list(left)
    if cap_end:
        r = profile(t1)
        c = (a[0] + dx * t1, a[1] + dy * t1)
        for k in range(1, 4):
            ang = math.pi / 2 - k * math.pi / 4
            pts.append((c[0] + (nx * math.sin(ang) + ux * math.cos(ang)) * r,
                        c[1] + (ny * math.sin(ang) + uy * math.cos(ang)) * r))
    pts += list(reversed(right))
    if cap_start:
        r = profile(t0)
        c = (a[0] + dx * t0, a[1] + dy * t0)
        for k in range(1, 4):
            ang = -math.pi / 2 - k * math.pi / 4
            pts.append((c[0] + (nx * math.sin(ang) + ux * math.cos(ang)) * r,
                        c[1] + (ny * math.sin(ang) + uy * math.cos(ang)) * r))
    return catmull_rom_closed(pts)


def bulge(r0, peak, r1, at=0.3):
    """Radius profile that swells to `peak` at `at` (muscle belly) and tapers to r1."""
    def f(t):
        if t <= at:
            s = t / at
            return r0 + (peak - r0) * math.sin(s * math.pi / 2)
        s = (t - at) / (1 - at)
        return peak + (r1 - peak) * (1 - math.cos(s * math.pi / 2))
    return f


def offset_points(origin, pts, flip=1):
    return [(origin[0] + x * flip, origin[1] + y) for x, y in pts]


# ---------------------------------------------------------------- the player

POSES = {
    # Forehand drive just before contact: hips and shoulders turning, racket low behind.
    "hit": dict(
        head=(196, 58),
        torso=[(150, 104), (172, 96), (204, 104), (214, 124), (206, 168), (196, 206),
               (162, 212), (138, 206), (134, 168), (138, 128)],
        hips=((146, 222), (178, 222)),
        far_leg=[(150, 222), (104, 294), (76, 376)],
        near_leg=[(176, 222), (222, 290), (240, 376)],
        far_arm=[(204, 116), (240, 146), (272, 134)],
        near_arm=[(146, 116), (104, 166), (64, 196)],
        racket_angle=200, folds=[[(160, 130), (178, 150), (186, 176)], [(150, 170), (166, 190)]],
    ),
    # Ready stance: knees bent, weight forward, racket in front.
    "ready": dict(
        head=(180, 62),
        torso=[(138, 106), (160, 98), (192, 104), (202, 124), (196, 168), (186, 208),
               (152, 214), (130, 208), (126, 168), (130, 128)],
        hips=((142, 224), (170, 224)),
        far_leg=[(146, 224), (110, 300), (94, 380)],
        near_leg=[(168, 224), (212, 296), (202, 380)],
        far_arm=[(152, 124), (150, 178), (186, 196)],
        near_arm=[(190, 118), (214, 182), (252, 176)],
        racket_angle=-25, folds=[[(150, 132), (166, 152), (170, 178)], [(140, 176), (156, 194)]],
    ),
}


def player_svg(pose, c, pid):
    """c: palette. pid: unique id prefix for filters."""
    p = POSES[pose]
    out = []

    def layer(shapes, shade=True):
        f = f' filter="url(#{pid}-shade)"' if shade else ""
        out.append(f"<g{f}>" + "".join(shapes) + "</g>")

    def leg_shapes(pts, skin, near):
        hip, knee, ankle = pts
        thigh = bulge(23, 25, 15, 0.35)
        calf = bulge(15, 17, 9, 0.3)
        shapes = [] if near else [shorts_leg(pts)]
        shapes += [
            # bare thigh starts at the shorts hem
            f'<path d="{limb_outline(hip, knee, thigh, 0.5, 1.0, cap_start=False)}" fill="{skin}"/>',
            f'<path d="{limb_outline(knee, ankle, calf)}" fill="{skin}"/>',
        ]
        # sneaker
        ax, ay = ankle
        shoe = [(ax - 13, ay - 4), (ax - 2, ay - 9), (ax + 12, ay - 5), (ax + 26, ay + 2),
                (ax + 31, ay + 9), (ax + 26, ay + 14), (ax - 14, ay + 14), (ax - 17, ay + 6)]
        shapes.append(f'<path d="{catmull_rom_closed(shoe)}" fill="{c["shoe"]}"/>')
        shapes.append(f'<path d="M{ax-15},{ay+11} L{ax+29},{ay+11}" stroke="{c["sole"]}" stroke-width="5" stroke-linecap="round"/>')
        return shapes

    def shorts_leg(pts):
        hip, knee, _ = pts
        thigh = bulge(23, 25, 15, 0.35)
        return (f'<path d="{limb_outline(hip, knee, lambda t: thigh(max(t, 0)) + 4, -0.2, 0.52, cap_start=False, cap_end=False)}" '
                f'fill="{c["shorts"]}"/>')

    def leg_details(pts, near):
        hip, knee, ankle = pts
        o = []
        hem = lerp(hip, knee, 0.5)
        # hem line across the shorts leg
        dx, dy = knee[0] - hip[0], knee[1] - hip[1]
        ln = math.hypot(dx, dy)
        nx, ny = -dy / ln * 30, dx / ln * 30
        o.append(f'<path d="M{hem[0]-nx:.1f},{hem[1]-ny:.1f} L{hem[0]+nx:.1f},{hem[1]+ny:.1f}" '
                 f'stroke="{c["line"]}" stroke-width="2.5" stroke-opacity="0.5"/>')
        # laces
        ax, ay = ankle
        o.append(f'<path d="M{ax+2},{ay-5} l6,4 M{ax+8},{ay-3} l6,4" stroke="{c["line"]}" stroke-width="2" stroke-opacity="0.5"/>')
        return o

    def arm_shapes(pts, skin, sleeve):
        sh, el, wr = pts
        upper = bulge(14, 16, 10, 0.35)
        fore = bulge(11, 12, 7, 0.25)
        return [
            f'<path d="{limb_outline(sh, el, upper)}" fill="{skin}"/>',
            f'<path d="{limb_outline(el, wr, fore)}" fill="{skin}"/>',
            f'<path d="{limb_outline(sh, el, lambda t: upper(t) + 3, 0, 0.42, cap_end=False)}" fill="{sleeve}"/>',
            # hand: a closed fist around the handle
            f'<ellipse cx="{wr[0]}" cy="{wr[1]}" rx="10" ry="9" fill="{skin}"/>',
        ]

    def racket(pts):
        sh, el, wr = pts
        a = math.radians(p["racket_angle"])
        hx, hy = wr[0] + math.cos(a) * 14, wr[1] + math.sin(a) * 14     # end of handle
        bx, by = wr[0] + math.cos(a) * 42, wr[1] + math.sin(a) * 42     # blade centre
        deg = p["racket_angle"] + 90
        return [
            f'<path d="M{wr[0]-math.cos(a)*6:.1f},{wr[1]-math.sin(a)*6:.1f} L{hx:.1f},{hy:.1f}" '
            f'stroke="{c["wood"]}" stroke-width="10" stroke-linecap="round"/>',
            f'<ellipse cx="{bx:.1f}" cy="{by:.1f}" rx="25" ry="28" transform="rotate({deg} {bx:.1f} {by:.1f})" '
            f'fill="{c["rubber"]}" stroke="{c["edge"]}" stroke-width="3"/>',
            f'<ellipse cx="{bx-5:.1f}" cy="{by-6:.1f}" rx="10" ry="7" transform="rotate({deg} {bx:.1f} {by:.1f})" '
            f'fill="#ffffff" fill-opacity="0.18"/>',
        ]

    hx, hy = p["head"]

    # far leg and far arm (in shadow)
    layer(leg_shapes(p["far_leg"], c["skin_far"], False))
    layer(arm_shapes(p["far_arm"], c["skin_far"], c["shirt_far"]))

    # shorts (pelvis) and torso
    (h1, h2) = p["hips"]
    t = p["torso"]
    pelvis = [(t[7][0] - 2, t[7][1] - 10), (t[6][0], t[6][1] - 12), (t[5][0] + 2, t[5][1] - 8),
              (h2[0] + 22, h2[1] + 10), (h2[0] + 4, h2[1] + 24), ((h1[0] + h2[0]) / 2, h1[1] + 12),
              (h1[0] - 6, h1[1] + 24), (h1[0] - 22, h1[1] + 10)]
    layer([f'<path d="{catmull_rom_closed(pelvis)}" fill="{c["shorts"]}"/>', shorts_leg(p["near_leg"]),
           f'<path d="{catmull_rom_closed(t)}" fill="{c["shirt"]}"/>'])
    # shirt details: folds, hem, side panel
    out.append(f'<path d="{catmull_rom_open([t[6], ((t[6][0]+t[7][0])/2, t[6][1]+4), t[7]])}" fill="none" '
               f'stroke="{c["line"]}" stroke-width="2.5" stroke-opacity="0.45"/>')
    for fold in p["folds"]:
        out.append(f'<path d="{catmull_rom_open(fold)}" fill="none" stroke="{c["fold"]}" stroke-width="3" stroke-opacity="0.3" stroke-linecap="round"/>')

    # near leg
    near_leg_shapes = leg_shapes(p["near_leg"], c["skin"], True)
    layer(near_leg_shapes)
    out.extend(leg_details(p["near_leg"], True))

    # neck, head, face, hair
    neck_base = ((t[1][0] + t[2][0]) / 2 + 2, t[1][1] + 4)
    head_pts = offset_points((hx, hy), [(-19, -22), (-2, -29), (15, -23), (22, -10), (22, -4), (28, 4),
                                        (22, 8), (23, 13), (19, 22), (8, 27), (-6, 21), (-15, 13), (-22, 0)])
    layer([f'<path d="{limb_outline(neck_base, (hx - 3, hy + 16), lambda t_: 11 - t_ * 1.5)}" fill="{c["skin"]}"/>',
           f'<path d="{catmull_rom_closed(head_pts)}" fill="{c["skin"]}"/>'])
    hair = offset_points((hx, hy), [(-23, 4), (-25, -16), (-12, -31), (6, -32), (20, -24), (22, -15),
                                    (12, -18), (3, -14), (-6, -8), (-11, 3)])
    out.append(f'<path d="{catmull_rom_closed(hair)}" fill="{c["hair"]}"/>')
    out.append(f'<path d="{catmull_rom_open(offset_points((hx, hy), [(-16, -22), (-4, -28), (10, -27)]))}" '
               f'fill="none" stroke="{c["hair_hi"]}" stroke-width="3" stroke-linecap="round" stroke-opacity="0.6"/>')
    # ear, eye, brow, mouth
    out.append(f'<ellipse cx="{hx-8}" cy="{hy+2}" rx="5" ry="7" fill="{c["skin_far"]}"/>')
    out.append(f'<path d="M{hx+11},{hy-3} q4,-3 8,0 q-4,2 -8,0 Z" fill="{c["eye"]}"/>')
    out.append(f'<path d="M{hx+9},{hy-9} q6,-4 12,-1" fill="none" stroke="{c["hair"]}" stroke-width="2.5" stroke-linecap="round"/>')
    out.append(f'<path d="M{hx+17},{hy+14} q3,1 5,0" fill="none" stroke="{c["line"]}" stroke-width="2" stroke-opacity="0.6" stroke-linecap="round"/>')

    # near arm and racket on top
    layer(racket(p["near_arm"]), shade=False)
    layer(arm_shapes(p["near_arm"], c["skin"], c["shirt_near"]))
    return "\n".join(out)


def shade_filter(pid, rim_color, rim_opacity, flip=1):
    """Inner shadow on the lower right, light on the upper left, coloured rim light on the left edge."""
    return f'''
  <filter id="{pid}-shade" x="-10%" y="-10%" width="120%" height="120%">
    <feOffset in="SourceAlpha" dx="{-9 * flip}" dy="-7" result="o1"/>
    <feComposite in="SourceAlpha" in2="o1" operator="out" result="r1"/>
    <feGaussianBlur in="r1" stdDeviation="5" result="r1b"/>
    <feFlood flood-color="#120818" flood-opacity="0.55"/>
    <feComposite in2="r1b" operator="in" result="sh"/>
    <feComposite in="sh" in2="SourceAlpha" operator="in" result="shadow"/>
    <feOffset in="SourceAlpha" dx="{5 * flip}" dy="4" result="o2"/>
    <feComposite in="SourceAlpha" in2="o2" operator="out" result="r2"/>
    <feGaussianBlur in="r2" stdDeviation="2" result="r2b"/>
    <feFlood flood-color="{rim_color}" flood-opacity="{rim_opacity}"/>
    <feComposite in2="r2b" operator="in" result="rl"/>
    <feComposite in="rl" in2="SourceAlpha" operator="in" result="rim"/>
    <feMerge><feMergeNode in="SourceGraphic"/><feMergeNode in="shadow"/><feMergeNode in="rim"/></feMerge>
  </filter>'''


REAL = dict(skin="#e9a77c", skin_far="#b87856", shirt="url(#shirtGrad)", shirt_near="#ff8f3a",
            shirt_far="#c84d18", shorts="#1c2252", shoe="#f2f4fb", sole="#9aa3c4", hair="#2a1a12",
            hair_hi="#6b4a36", eye="#2a1a12", line="#3a1608", fold="#b8420f", accent="#ffffff", rubber="#d31a2c",
            edge="#1a1a1a", wood="#a8743f")
HOLO = dict(skin="#66f4ff", skin_far="#2ab3cc", shirt="#3fe9ff", shirt_near="#4ff0ff", shirt_far="#239fbb",
            shorts="#1f8ca8", shoe="#c4fdff", sole="#7cdfee", hair="#1a7f99", hair_hi="#c4fdff",
            eye="#0d4f60", line="#0d4f60", fold="#1a8fa8", accent="#e0feff", rubber="#a6fbff", edge="#e0feff",
            wood="#c4fdff")


def build():
    holo = player_svg("hit", HOLO, "holo")
    real = player_svg("ready", REAL, "real")
    grid = "".join(f'<line x1="512" y1="700" x2="{x}" y2="1300"/>' for x in range(-1400, 2500, 180))
    grid += "".join(f'<line x1="0" y1="{y}" x2="{S}" y2="{y}"/>' for y in (860, 885, 920, 970, 1040))
    return f'''<svg xmlns="http://www.w3.org/2000/svg" width="{S}" height="{S}" viewBox="0 0 {S} {S}">
<defs>
  <radialGradient id="bg" cx="50%" cy="38%" r="75%">
    <stop offset="0" stop-color="#2a1458"/><stop offset="0.55" stop-color="#120a2e"/><stop offset="1" stop-color="#05040f"/>
  </radialGradient>
  <linearGradient id="shirtGrad" x1="0" y1="0" x2="1" y2="1">
    <stop offset="0" stop-color="#ffb04a"/><stop offset="1" stop-color="#f0581c"/>
  </linearGradient>
  <filter id="glow" x="-30%" y="-30%" width="160%" height="160%">
    <feGaussianBlur stdDeviation="9" result="b"/>
    <feMerge><feMergeNode in="b"/><feMergeNode in="b"/><feMergeNode in="SourceGraphic"/></feMerge>
  </filter>
  <filter id="softglow" x="-50%" y="-50%" width="200%" height="200%">
    <feGaussianBlur stdDeviation="12" result="b"/>
    <feMerge><feMergeNode in="b"/><feMergeNode in="SourceGraphic"/></feMerge>
  </filter>
  <radialGradient id="floorShadow"><stop offset="0" stop-color="#000" stop-opacity="0.55"/><stop offset="1" stop-color="#000" stop-opacity="0"/></radialGradient>
  {shade_filter("real", "#8ff7ff", 0.55, flip=-1)}
  {shade_filter("holo", "#ffffff", 0.5)}
  <pattern id="scan" width="8" height="8" patternUnits="userSpaceOnUse">
    <rect width="8" height="5" fill="white"/><rect y="5" width="8" height="3" fill="white" fill-opacity="0.3"/>
  </pattern>
  <mask id="scanmask" maskUnits="userSpaceOnUse" x="-400" y="-400" width="2000" height="2000">
    <rect x="-400" y="-400" width="2000" height="2000" fill="url(#scan)"/>
  </mask>
  <clipPath id="floorclip"><rect x="0" y="842" width="{S}" height="{S - 842}"/></clipPath>
</defs>
<rect width="{S}" height="{S}" fill="url(#bg)"/>

<g clip-path="url(#floorclip)" stroke="#ff2bd6" stroke-width="3" fill="none" opacity="0.75" filter="url(#glow)">{grid}</g>
<line x1="0" y1="842" x2="{S}" y2="842" stroke="#ff7bea" stroke-width="4" filter="url(#glow)"/>

<!-- hologram opponent, standing behind the robot -->
<g transform="translate(70,330) scale(1.3)" opacity="0.62" mask="url(#scanmask)" filter="url(#softglow)">
{holo}
</g>

<!-- table, side view -->
<rect x="236" y="640" width="552" height="22" rx="4" fill="#0c3b8c"/>
<rect x="236" y="640" width="552" height="22" rx="4" fill="none" stroke="#33f0ff" stroke-width="4" filter="url(#glow)"/>
<rect x="300" y="662" width="16" height="182" fill="#1b1d33"/>
<rect x="708" y="662" width="16" height="182" fill="#1b1d33"/>
<rect x="507" y="598" width="10" height="44" fill="#e9ecff"/>
<line x1="500" y1="598" x2="524" y2="598" stroke="#ffffff" stroke-width="5"/>

<!-- robot on the far end -->
<rect x="246" y="604" width="92" height="36" rx="8" fill="#2a2f52" stroke="#33f0ff" stroke-width="3"/>
<rect x="282" y="520" width="22" height="88" rx="6" fill="#3a4170"/>
<path d="M250,470 L340,470 L326,520 L264,520 Z" fill="#2a2f52" stroke="#33f0ff" stroke-width="3"/>
<circle cx="330" cy="545" r="34" fill="#1d2140" stroke="#33f0ff" stroke-width="4" filter="url(#glow)"/>
<circle cx="330" cy="528" r="9" fill="#33f0ff"/><circle cx="315" cy="555" r="9" fill="#33f0ff"/><circle cx="345" cy="555" r="9" fill="#33f0ff"/>

<!-- ball and trail -->
<path d="M366,540 Q480,420 580,520" fill="none" stroke="#fff4c2" stroke-width="10" stroke-linecap="round" stroke-dasharray="2 22" opacity="0.8" filter="url(#glow)"/>
<path d="M366,540 Q480,420 580,520" fill="none" stroke="#ffd27a" stroke-width="4" opacity="0.5"/>
<circle cx="588" cy="530" r="19" fill="#ffffff" filter="url(#softglow)"/>

<!-- real player on the near side, facing left -->
<ellipse cx="842" cy="842" rx="150" ry="16" fill="url(#floorShadow)"/>
<g transform="translate(1056,322) scale(-1.3,1.3)">
{real}
</g>
</svg>'''


if __name__ == "__main__":
    with open(sys.argv[1], "w") as f:
        f.write(build())
