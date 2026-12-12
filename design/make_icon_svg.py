import sys
S=1024
import math
def player(pose):
    # Skeleton in a 400x400 box, facing right, feet on y=395 (about 228 px per metre).
    if pose == 'hit':   # forehand backswing, weight on the back leg, racket low behind
        return dict(head=(192, 58), lean=0.18,
            shoulders=((150, 112), (196, 116)), waist=((140, 200), (184, 204)),
            far_leg=[(146, 222), (100, 296), (72, 380)], near_leg=[(172, 222), (214, 292), (238, 380)],
            far_arm=[(198, 118), (236, 150), (266, 140)],          # free arm reaching forward
            near_arm=[(150, 118), (104, 168), (66, 200)], paddle=(40, 214), paddle_tilt=-35)
    return dict(head=(178, 62), lean=0.12,                        # ready stance, knees bent
        shoulders=((140, 110), (192, 114)), waist=((134, 202), (180, 206)),
        far_leg=[(146, 224), (108, 300), (92, 382)], near_leg=[(168, 224), (208, 298), (198, 382)],
        far_arm=[(146, 116), (146, 176), (184, 196)],
        near_arm=[(190, 118), (214, 184), (254, 178)], paddle=(282, 166), paddle_tilt=20)

def capsule(p1, r1, p2, r2, fill):
    (x1, y1), (x2, y2) = p1, p2
    dx, dy = x2 - x1, y2 - y1
    d = math.hypot(dx, dy) or 1
    nx, ny = -dy / d, dx / d
    pts = [(x1 + nx * r1, y1 + ny * r1), (x2 + nx * r2, y2 + ny * r2),
           (x2 - nx * r2, y2 - ny * r2), (x1 - nx * r1, y1 - ny * r1)]
    poly = ' '.join(f'{x:.1f},{y:.1f}' for x, y in pts)
    return (f'<polygon points="{poly}" fill="{fill}"/>'
            f'<circle cx="{x1}" cy="{y1}" r="{r1}" fill="{fill}"/><circle cx="{x2}" cy="{y2}" r="{r2}" fill="{fill}"/>')

def figure_svg(p, c):
    """c: colours dict with skin, skin_far, shirt, shirt_far, shorts, shoe, hair, rubber, wood."""
    o = []
    def leg(pts, skin, shorts):
        hip, knee, ankle = pts
        o.append(capsule(hip, 23, knee, 15, shorts if False else skin))
        o.append(capsule(hip, 24, ((hip[0] * 2 + knee[0]) / 3, (hip[1] * 2 + knee[1]) / 3), 21, shorts))
        o.append(capsule(knee, 15, ankle, 9, skin))
        o.append(f'<ellipse cx="{ankle[0] + 12}" cy="{ankle[1] + 8}" rx="22" ry="9" fill="{c["shoe"]}"/>')
    def arm(pts, skin, sleeve):
        sh, el, wr = pts
        o.append(capsule(sh, 14, el, 10, skin))
        o.append(capsule(sh, 15, ((sh[0] * 3 + el[0]) / 4, (sh[1] * 3 + el[1]) / 4), 13, sleeve))
        o.append(capsule(el, 10, wr, 7, skin))
        o.append(f'<circle cx="{wr[0]}" cy="{wr[1]}" r="8" fill="{skin}"/>')
    # far side first (darker), then torso, then near side
    leg(p['far_leg'], c['skin_far'], c['shorts'])
    arm(p['far_arm'], c['skin_far'], c['shirt_far'])
    (sb, sf), (wb, wf) = p['shoulders'], p['waist']
    o.append(f'<path d="M{sb[0]},{sb[1]} Q{(sb[0]+sf[0])/2},{sb[1]-10} {sf[0]},{sf[1]} '
             f'Q{sf[0]+8},{(sf[1]+wf[1])/2} {wf[0]},{wf[1]} L{wb[0]},{wb[1]} '
             f'Q{wb[0]-10},{(sb[1]+wb[1])/2} {sb[0]},{sb[1]} Z" fill="{c["shirt"]}"/>')
    # shorts: from waist to upper thighs
    fh, nh = p['far_leg'][0], p['near_leg'][0]
    o.append(f'<path d="M{wb[0]-2},{wb[1]-4} L{wf[0]+4},{wf[1]-4} L{nh[0]+22},{nh[1]+18} '
             f'L{fh[0]-22},{fh[1]+18} Z" fill="{c["shorts"]}"/>')
    leg(p['near_leg'], c['skin'], c['shorts'])
    # neck and head
    hx, hy = p['head']
    nx = (sb[0] + sf[0]) / 2 + 6
    o.append(capsule((nx, sb[1] - 4), 11, (hx - 4, hy + 18), 10, c['skin']))
    o.append(f'<ellipse cx="{hx}" cy="{hy}" rx="23" ry="27" fill="{c["skin"]}"/>')
    o.append(f'<path d="M{hx-24},{hy+2} Q{hx-24},{hy-30} {hx+4},{hy-28} Q{hx+22},{hy-26} {hx+20},{hy-12} '
             f'Q{hx},{hy-16} {hx-10},{hy+6} Q{hx-16},{hy+16} {hx-24},{hy+2} Z" fill="{c["hair"]}"/>')
    o.append(f'<circle cx="{hx-6}" cy="{hy+2}" r="5" fill="{c["skin_far"]}"/>')  # ear
    # racket: handle from the hand, then the blade
    wx, wy = p['near_arm'][-1]; px, py = p['paddle']
    o.append(f'<line x1="{wx}" y1="{wy}" x2="{(wx+px)/2}" y2="{(wy+py)/2}" stroke="{c["wood"]}" stroke-width="9" stroke-linecap="round"/>')
    o.append(f'<ellipse cx="{px}" cy="{py}" rx="22" ry="26" transform="rotate({p["paddle_tilt"]} {px} {py})" fill="{c["rubber"]}"/>')
    arm(p['near_arm'], c['skin'], c.get('sleeve', c['shirt']))
    return '\n'.join(o)

holo=player('hit'); solid=player('ready')
svg=f'''<svg xmlns="http://www.w3.org/2000/svg" width="{S}" height="{S}" viewBox="0 0 {S} {S}">
<defs>
  <radialGradient id="bg" cx="50%" cy="38%" r="75%">
    <stop offset="0" stop-color="#2a1458"/><stop offset="0.55" stop-color="#120a2e"/><stop offset="1" stop-color="#05040f"/>
  </radialGradient>
  <linearGradient id="floor" x1="0" y1="0" x2="0" y2="1">
    <stop offset="0" stop-color="#ff2bd6" stop-opacity="0.0"/><stop offset="1" stop-color="#ff2bd6" stop-opacity="0.9"/>
  </linearGradient>
  <linearGradient id="solid" x1="0" y1="0" x2="0" y2="1">
    <stop offset="0" stop-color="#ffb347"/><stop offset="1" stop-color="#ff5a1f"/>
  </linearGradient>
  <filter id="glow" x="-30%" y="-30%" width="160%" height="160%">
    <feGaussianBlur stdDeviation="9" result="b"/>
    <feMerge><feMergeNode in="b"/><feMergeNode in="b"/><feMergeNode in="SourceGraphic"/></feMerge>
  </filter>
  <filter id="softglow" x="-50%" y="-50%" width="200%" height="200%">
    <feGaussianBlur stdDeviation="14" result="b"/>
    <feMerge><feMergeNode in="b"/><feMergeNode in="SourceGraphic"/></feMerge>
  </filter>
  <pattern id="scan" width="8" height="8" patternUnits="userSpaceOnUse">
    <rect width="8" height="5" fill="white"/><rect y="5" width="8" height="3" fill="white" fill-opacity="0.35"/>
  </pattern>
  <mask id="scanmask" maskUnits="userSpaceOnUse" x="-400" y="-400" width="2000" height="2000"><rect x="-400" y="-400" width="2000" height="2000" fill="url(#scan)"/></mask>
  <clipPath id="floorclip"><rect x="0" y="842" width="{S}" height="{S-842}"/></clipPath>
</defs>
<rect width="{S}" height="{S}" fill="url(#bg)"/>

<!-- neon perspective floor -->
<g clip-path="url(#floorclip)" stroke="#ff2bd6" stroke-width="3" fill="none" opacity="0.75" filter="url(#glow)">
  {''.join(f'<line x1="512" y1="700" x2="{x}" y2="1300"/>' for x in range(-1400,2500,180))}
  {''.join(f'<line x1="0" y1="{y}" x2="{S}" y2="{y}"/>' for y in (860,885,920,970,1040))}
</g>
<line x1="0" y1="842" x2="{S}" y2="842" stroke="#ff7bea" stroke-width="4" filter="url(#glow)"/>

<!-- hologram opponent (behind the robot) -->
<g transform="translate(70,330) scale(1.3)" opacity="0.6" mask="url(#scanmask)" filter="url(#softglow)">
  {figure_svg(holo, dict(skin='#5ff4ff', skin_far='#2bb8cc', shirt='#33f0ff', shirt_far='#22a9c2', shorts='#1c8fa8', shoe='#bffcff', hair='#1c8fa8', rubber='#9ffcff', wood='#bffcff'))}
</g>

<!-- table: side view -->
<g>
  <rect x="236" y="640" width="552" height="22" rx="4" fill="#0c3b8c"/>
  <rect x="236" y="640" width="552" height="22" rx="4" fill="none" stroke="#33f0ff" stroke-width="4" filter="url(#glow)"/>
  <rect x="300" y="662" width="16" height="182" fill="#1b1d33"/>
  <rect x="708" y="662" width="16" height="182" fill="#1b1d33"/>
  <rect x="507" y="598" width="10" height="44" fill="#e9ecff"/>
  <line x1="500" y1="598" x2="524" y2="598" stroke="#ffffff" stroke-width="5"/>
</g>

<!-- robot on the far end -->
<g>
  <rect x="246" y="604" width="92" height="36" rx="8" fill="#2a2f52" stroke="#33f0ff" stroke-width="3"/>
  <rect x="282" y="520" width="22" height="88" rx="6" fill="#3a4170"/>
  <path d="M250,470 L340,470 L326,520 L264,520 Z" fill="#2a2f52" stroke="#33f0ff" stroke-width="3"/>
  <circle cx="330" cy="545" r="34" fill="#1d2140" stroke="#33f0ff" stroke-width="4" filter="url(#glow)"/>
  <circle cx="330" cy="528" r="9" fill="#33f0ff"/><circle cx="315" cy="555" r="9" fill="#33f0ff"/><circle cx="345" cy="555" r="9" fill="#33f0ff"/>
</g>

<!-- ball and trail -->
<path d="M366,540 Q480,420 580,520" fill="none" stroke="#fff4c2" stroke-width="10" stroke-linecap="round" stroke-dasharray="2 22" opacity="0.8" filter="url(#glow)"/>
<path d="M366,540 Q480,420 580,520" fill="none" stroke="#ffd27a" stroke-width="4" opacity="0.5"/>
<circle cx="588" cy="530" r="19" fill="#ffffff" filter="url(#softglow)"/>

<!-- solid player on the near side, facing left -->
<g transform="translate(1046,322) scale(-1.3,1.3)">
  {figure_svg(solid, dict(skin='#f1b58c', skin_far='#c98b66', shirt='url(#solid)', sleeve='#ff9a3c', shirt_far='#d9561c', shorts='#1d2350', shoe='#f4f6ff', hair='#2b1a12', rubber='#d41c2e', wood='#8b5a2b'))}
</g>
</svg>'''
open(sys.argv[1],'w').write(svg)
