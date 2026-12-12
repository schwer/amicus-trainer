import sys
S=1024
def player(pose):
    # figure in a 400x400 box, facing right, feet at y=395
    if pose=='hit':   # forehand: racket coming through, body rotated
        return dict(head=(185,62), neck=(178,112), hip=(140,232),
            legs=[[(140,232),(95,305),(60,392)],[(140,232),(200,300),(235,392)]],
            free=[(185,130),(240,175),(270,168)],
            arm=[(165,132),(105,190),(52,215)], paddle=(22,232), handle_dir=(-1,0.7))
    else:             # ready stance, knees bent, racket forward
        return dict(head=(170,78), neck=(165,125), hip=(140,240),
            legs=[[(140,240),(100,310),(80,392)],[(140,240),(195,315),(215,392)]],
            free=[(168,140),(215,190),(245,205)],
            arm=[(160,140),(205,200),(255,190)], paddle=(282,172), handle_dir=(-1,0.5))
def figure_svg(p, color, paddle_fill, paddle_rubber, width_scale=1):
    pts=lambda l:' '.join(f'{x},{y}' for x,y in l)
    o=[]
    for leg in p['legs']:
        o.append(f'<polyline points="{pts(leg)}" fill="none" stroke="{color}" stroke-width="{44*width_scale}" stroke-linecap="round" stroke-linejoin="round"/>')
    o.append(f'<polyline points="{pts([p["neck"],p["hip"]])}" fill="none" stroke="{color}" stroke-width="{78*width_scale}" stroke-linecap="round"/>')
    o.append(f'<polyline points="{pts(p["free"])}" fill="none" stroke="{color}" stroke-width="{30*width_scale}" stroke-linecap="round" stroke-linejoin="round"/>')
    o.append(f'<polyline points="{pts(p["arm"])}" fill="none" stroke="{color}" stroke-width="{30*width_scale}" stroke-linecap="round" stroke-linejoin="round"/>')
    hx,hy=p['arm'][-1]; px,py=p['paddle']
    o.append(f'<line x1="{hx}" y1="{hy}" x2="{px}" y2="{py}" stroke="{paddle_fill}" stroke-width="16" stroke-linecap="round"/>')
    o.append(f'<ellipse cx="{px}" cy="{py}" rx="36" ry="40" fill="{paddle_rubber}"/>')
    hx,hy=p['head']
    o.append(f'<circle cx="{hx}" cy="{hy}" r="40" fill="{color}"/>')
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
  {figure_svg(holo,'#33f0ff','#c8feff','#7af6ff')}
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
  {figure_svg(solid,'url(#solid)','#8b5a2b','#d41c2e')}
</g>
</svg>'''
open(sys.argv[1],'w').write(svg)
