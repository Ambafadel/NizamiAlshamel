#!/usr/bin/env python3
"""توليد هوية «النظام المتكامل» — عمار بافضل من خط Amiri (OFL).

يُنتج:
  - assets/branding/icon_monogram.svg   (ختم متشابك بمتجهات عربية مشكّلة، بلا اعتماد على خط الجهاز)
  - assets/branding/wordmark.svg        (شعار أفقي)
  - assets/branding/app_icon.png        (1024×1024)
  - assets/branding/play_store_icon.png (512×512)
  - android/app/src/main/res/...        (أيقونة تكيّفية + كثافات mipmap)
  - ios/Runner/Assets.xcassets/...      (أيقونات iOS)

الاعتماديات (تُثبَّت مؤقتاً عند الرغبة في إعادة التوليد):
  pip install Pillow uharfbuzz freetype-py

الخط: assets/fonts/Amiri-Bold.ttf — ترخيص SIL OFL 1.1 (انظر OFL-Amiri.txt).
"""

"""Shape Arabic with HarfBuzz and decompose TrueType outlines into SVG/Android
path commands — so the monogram is self-contained vector art on every device."""
import sys, os, math, pathlib
sys.path.insert(0, '/tmp/pillow_lib')
import freetype, uharfbuzz as hb
from PIL import Image, ImageDraw, ImageChops

ROOT = str(pathlib.Path(__file__).resolve().parents[1])
FONT = os.path.join(ROOT, 'assets/fonts/Amiri-Bold.ttf')
RED      = '#B42318'
RED_DARK = '#7A1410'

def shaped_glyphs(text, font_path=FONT):
    with open(font_path, 'rb') as f:
        face = hb.Face(f.read())
    hfont = hb.Font(face)
    buf = hb.Buffer()
    buf.add_str(text)
    buf.guess_segment_properties()
    hb.shape(hfont, buf, {'kern': True, 'liga': True, 'rlig': True})
    ft = freetype.Face(font_path)
    ft.set_char_size(1000 * 64)
    out, x = [], 0
    for info, pos in zip(buf.glyph_infos, buf.glyph_positions):
        ft.load_glyph(info.codepoint, freetype.FT_LOAD_NO_SCALE)
        o = ft.glyph.outline
        out.append(([(p[0], p[1]) for p in o.points], list(o.tags),
                    list(o.contours), (x + pos.x_offset, pos.y_offset)))
        x += pos.x_advance
    return out, x

def mid(a, b): return ((a[0]+b[0])/2, (a[1]+b[1])/2)

def glyph_commands(pts, tags, contours, ox, oy):
    out, prev = [], -1
    for end in contours:
        sp = pts[prev+1:end+1]; st = tags[prev+1:end+1]; prev = end
        if not sp: continue
        on = [bool(t & 1) for t in st]
        if not on[0]:
            if on[-1]:
                sp = sp[-1:] + sp[:-1]; on = on[-1:] + on[:-1]
            else:
                sp = [mid(sp[-1], sp[0])] + sp; on = [True] + on
        P = lambda i: (sp[i][0]+ox, sp[i][1]+oy)
        out.append(('M', P(0)))
        i, n = 1, len(sp)
        while i < n:
            if on[i]:
                out.append(('L', P(i))); i += 1
            elif i+1 < n and not on[i+1]:
                out.append(('Q', P(i), mid(P(i), P(i+1)))); i += 1
            elif i+1 < n:
                out.append(('Q', P(i), P(i+1))); i += 2
            else:
                out.append(('Q', P(i), P(0))); i += 1
        out.append(('Z',))
    return out

def word_commands(text, ox=0, oy=0):
    glyphs, adv = shaped_glyphs(text)
    cmds = []
    for pts, tags, contours, (gx, gy) in glyphs:
        cmds.extend(glyph_commands(pts, tags, contours, ox+gx, oy+gy))
    return cmds, adv

def svg_d(cmds, scale=1.0, tx=0.0, ty=0.0, flip_y=True):
    """Map font units (Y up) into a viewBox (Y down)."""
    def M(p): return (p[0]*scale+tx, (-p[1] if flip_y else p[1])*scale+ty)
    parts=[]
    f=lambda v: f'{v:.1f}'.rstrip('0').rstrip('.')
    for c in cmds:
        if c[0]=='M' or c[0]=='L':
            p=M(c[1]); parts.append(f'{c[0]}{f(p[0])} {f(p[1])}')
        elif c[0]=='Q':
            a,b=M(c[1]),M(c[2]); parts.append(f'Q{f(a[0])} {f(a[1])} {f(b[0])} {f(b[1])}')
        elif c[0]=='Z': parts.append('Z')
    return ' '.join(parts)


SS = 4  # supersampling

def flatten(cmds, steps=14):
    """Return list of closed polylines (list of (x,y)) from M/L/Q/Z commands."""
    polys, cur, start = [], [], None
    for c in cmds:
        if c[0]=='M':
            if cur: polys.append(cur)
            cur=[c[1]]; start=c[1]
        elif c[0]=='L':
            cur.append(c[1])
        elif c[0]=='Q':
            p0=cur[-1]; p1,p2=c[1],c[2]
            for k in range(1,steps+1):
                t=k/steps; u=1-t
                cur.append((u*u*p0[0]+2*u*t*p1[0]+t*t*p2[0],
                            u*u*p0[1]+2*u*t*p1[1]+t*t*p2[1]))
        elif c[0]=='Z':
            if cur: polys.append(cur); cur=[]
    if cur: polys.append(cur)
    return polys

def draw_cmds(base, cmds, color, scale, tx, ty, flip_y=True):
    """Render a set of contour commands with even-odd hole handling."""
    W,H = base.size
    glyph_mask = Image.new('L', (W,H), 0)
    polys = flatten(cmds)
    # group contours by glyph via 'M' start? simply XOR each contour (even-odd)
    layer = Image.new('L', (W,H), 0)
    d = ImageDraw.Draw(layer)
    def X(p): return (p[0]*scale+tx, ((-p[1] if flip_y else p[1])*scale+ty))
    for poly in polys:
        d.polygon([X(p) for p in poly], fill=255)
        glyph_mask = ImageChops.difference(glyph_mask, layer)
        layer = Image.new('L', (W,H), 0)
        d = ImageDraw.Draw(layer)
    ink = Image.new('RGBA', (W,H), color)
    base.paste(ink, (0,0), glyph_mask)
    return base

def bezier(p0,p1,p2,p3,steps=40):
    out=[]
    for k in range(steps+1):
        t=k/steps; u=1-t
        out.append((u**3*p0[0]+3*u*u*t*p1[0]+3*u*t*t*p2[0]+t**3*p3[0],
                    u**3*p0[1]+3*u*u*t*p1[1]+3*u*t*t*p2[1]+t**3*p3[1]))
    return out

def stroke(base, pts, width, color, S=1.0, closed=False):
    d=ImageDraw.Draw(base)
    xy=[(x*S*SS,y*S*SS) for x,y in pts]
    d.line(xy, fill=color, width=max(1,int(width*S*SS)), joint='curve')
    r=width*S*SS/2
    for x,y in (xy[:1]+xy[-1:]) if closed else (xy[0],xy[-1]):
        d.ellipse((x-r,y-r,x+r,y+r), fill=color)

def compose(size=512):
    """108x108 design space → size px. White ground, crimson interlocked monogram."""
    S = size/108.0
    img = Image.new('RGBA', (size*SS, size*SS), (255,255,255,255))
    RED_RGBA=(180,35,24,255); DARK_RGBA=(122,20,16,255)

    # Ceremonial Tughra stems rising on the right from «عمار»
    stroke(img, [(83,50),(83,22),(86,18),(89,22),(89,46)], 1.9, RED_RGBA, S)
    stroke(img, [(77,47),(77,29),(80,26)], 1.3, DARK_RGBA, S)
    d=ImageDraw.Draw(img)
    cx,cy,rr=86*S*SS,14*S*SS,1.7*S*SS
    d.ellipse((cx-rr,cy-rr,cx+rr,cy+rr), fill=RED_RGBA)

    # Lower sweeping flourish (Tughra "hana") beneath the words
    sweep = (bezier((17,79),(26,94),(82,95),(94,78))
             + bezier((94,78),(97,73),(92,70),(89,76)))
    stroke(img, sweep, 2.1, RED_RGBA, S)
    stroke(img, bezier((23,80),(36,89),(76,90),(89,77)), 0.9, DARK_RGBA, S)

    # «بافضل» — lower word, broad and anchored
    c2, adv2 = word_commands('بافضل')
    s2 = 0.0280
    x2 = (108 - adv2*s2)/2 + 0
    draw_cmds(img, c2, RED_RGBA, S*SS*s2, x2*S*SS, 75*S*SS)

    # «عمار» — upper word, interlaced over the right half of «بافضل»
    # White halo first so the over/under weave is legible.
    c1, adv1 = word_commands('عمار')
    s1 = 0.0280
    x1 = (108 - adv1*s1)/2 + 7
    draw_cmds(img, c1, (255,255,255,255), S*SS*s1, x1*S*SS+1.2*S*SS, 52*S*SS+1.2*S*SS)
    draw_cmds(img, c1, DARK_RGBA, S*SS*s1, x1*S*SS, 52*S*SS)

    return img.resize((size,size), Image.Resampling.LANCZOS)



def w(path, content):
    p=os.path.join(ROOT,path)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p,'w',encoding='utf-8') as f: f.write(content)
    print('wrote', path, len(content), 'bytes')

def f(v): return f'{v:.2f}'.rstrip('0').rstrip('.')

def poly_path(points):
    return 'M' + ' L'.join(f'{f(x)} {f(y)}' for x,y in points)

def flourish_svg():
    stems = (
      f'<path d="M83 50 L83 22 Q83 18 86 18 Q89 18 89 22 L89 46" fill="none" stroke="{RED}" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"/>'
      f'<path d="M77 47 L77 29 Q77 26 80 26" fill="none" stroke="{RED_DARK}" stroke-width="1.3" stroke-linecap="round"/>'
      f'<circle cx="86" cy="14" r="1.7" fill="{RED}"/>'
    )
    sweep = bezier((17,79),(26,94),(82,95),(94,78)) + bezier((94,78),(97,73),(92,70),(89,76))
    inner = bezier((23,80),(36,89),(76,90),(89,77))
    return (stems
      + f'<path d="{poly_path(sweep)}" fill="none" stroke="{RED}" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"/>'
      + f'<path d="{poly_path(inner)}" fill="none" stroke="{RED_DARK}" stroke-width="0.9" stroke-linecap="round"/>')

def monogram_paths():
    s1 = s2 = 0.0280
    c1, a1 = word_commands('عمار')
    c2, a2 = word_commands('بافضل')
    x1 = (108 - a1*s1)/2 + 7
    x2 = (108 - a2*s2)/2
    lower = svg_d(c2, s2, x2, 75)
    upper_halo = svg_d(c1, s1, x1+1.2, 52+1.2)
    upper = svg_d(c1, s1, x1, 52)
    return lower, upper_halo, upper



def main():
    lower, upper_halo, upper = monogram_paths()
    sweep = bezier((17,79),(26,94),(82,95),(94,78)) + bezier((94,78),(97,73),(92,70),(89,76))
    inner = bezier((23,80),(36,89),(76,90),(89,77))
    flourish = flourish_svg()

    # ── Self-contained SVG monogram (shaped Arabic outlines, zero font deps) ───
    svg = f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 108 108" width="108" height="108" role="img" aria-label="عمار بافضل">
      <title>عمار بافضل — النظام المتكامل</title>
      <rect width="108" height="108" fill="#FFFFFF"/>
      {flourish}
      <path d="{lower}" fill="{RED}" fill-rule="evenodd"/>
      <path d="{upper_halo}" fill="#FFFFFF" fill-rule="evenodd"/>
      <path d="{upper}" fill="{RED_DARK}" fill-rule="evenodd"/>
    </svg>
    '''
    w('assets/branding/icon_monogram.svg', svg)

    # ── Horizontal wordmark lockup: monogram + «النظام المتكامل» ──────────────
    c_title, a_title = word_commands('النظام المتكامل')
    title_s = 0.018
    title_d = svg_d(c_title, title_s, 108 + 20, 62)
    c_sub, a_sub = word_commands('عمار بافضل')
    sub_s = 0.010
    sub_d = svg_d(c_sub, sub_s, 108 + 20, 78)
    wordmark = f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {int(math.ceil(108+20+a_title*title_s+10))} 108" height="108" role="img" aria-label="النظام المتكامل — عمار بافضل">
      <title>النظام المتكامل · عمار بافضل</title>
      <g transform="translate(0,0) scale(1)">
        <rect x="0" y="0" width="108" height="108" rx="18" fill="#FFFFFF"/>
        {flourish}
        <path d="{lower}" fill="{RED}" fill-rule="evenodd"/>
        <path d="{upper_halo}" fill="#FFFFFF" fill-rule="evenodd"/>
        <path d="{upper}" fill="{RED_DARK}" fill-rule="evenodd"/>
      </g>
      <path d="{title_d}" fill="{RED_DARK}" fill-rule="evenodd"/>
      <path d="{sub_d}" fill="{RED}" fill-rule="evenodd"/>
    </svg>
    '''
    w('assets/branding/wordmark.svg', wordmark)

    # ── Android VectorDrawable foreground (108dp viewport, 72dp safe zone) ───
    def android_d(d):
        # Our SVG d already uses absolute M/L/Q/Z with numeric coords; Android
        # VectorDrawable supports the same commands (space/comma separated).
        return d.replace('Q', 'Q').replace('Z', 'Z')
    vdraw = f'''<?xml version="1.0" encoding="utf-8"?>
    <!-- Generating source: tools/build_branding.py · shaped Amiri Bold outlines (OFL) -->
    <vector xmlns:android="http://schemas.android.com/apk/res/android"
        android:width="108dp"
        android:height="108dp"
        android:viewportWidth="108"
        android:viewportHeight="108">
        <!-- Tughra-style interlocked «عمار بافضل» wordmark in crimson -->
        <path
            android:fillColor="#FFFFFFFF"
            android:pathData="{lower}"
            android:fillType="evenOdd" />
        <path
            android:fillColor="#FFFFFFFF"
            android:pathData="{upper_halo}"
            android:fillType="evenOdd" />
        <path
            android:fillColor="#FF7A1410"
            android:pathData="{upper}"
            android:fillType="evenOdd" />
        <path
            android:strokeColor="#FFB42318"
            android:strokeWidth="1.9"
            android:strokeLineCap="round"
            android:strokeLineJoin="round"
            android:pathData="M83,50 L83,22 Q83,18 86,18 Q89,18 89,22 L89,46" />
        <path
            android:strokeColor="#FF7A1410"
            android:strokeWidth="1.3"
            android:strokeLineCap="round"
            android:pathData="M77,47 L77,29 Q77,26 80,26" />
        <path
            android:fillColor="#FFB42318"
            android:pathData="M87.7,14 A1.7,1.7 0,1 1,84.3 14 A1.7,1.7 0,1 1,87.7 14 Z" />
        <path
            android:strokeColor="#FFB42318"
            android:strokeWidth="2.1"
            android:strokeLineCap="round"
            android:strokeLineJoin="round"
            android:pathData="{poly_path(sweep).replace(' ', '')}" />
        <path
            android:strokeColor="#FF7A1410"
            android:strokeWidth="0.9"
            android:strokeLineCap="round"
            android:pathData="{poly_path(inner).replace(' ', '')}" />
    </vector>
    '''
    w('android/app/src/main/res/drawable/ic_launcher_foreground.xml', vdraw)

    # ── Adaptive icon XMLs + background colour ────────────────────────────────
    adaptive = '''<?xml version="1.0" encoding="utf-8"?>
    <adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
        <background android:drawable="@color/ic_launcher_background" />
        <foreground android:drawable="@drawable/ic_launcher_foreground" />
    </adaptive-icon>
    '''
    for name in ['ic_launcher.xml','ic_launcher_round.xml']:
        w(f'android/app/src/main/res/mipmap-anydpi-v26/{name}', adaptive)
    w('android/app/src/main/res/values/colors.xml', '''<?xml version="1.0" encoding="utf-8"?>
    <resources>
        <color name="ic_launcher_background">#FFFFFF</color>
        <color name="brand_red">#B42318</color>
        <color name="brand_red_dark">#7A1410</color>
    </resources>
    ''')

    # ── Raster launcher icons for every density + store icons ─────────────────
    def round_mask(img):
        size=img.size[0]
        mask=Image.new('L',(size*4,size*4),0)
        ImageDraw.Draw(mask).ellipse((0,0,size*4-1,size*4-1),fill=255)
        mask=mask.resize((size,size),Image.Resampling.LANCZOS)
        out=img.copy()
        white=Image.new('RGBA',out.size,(255,255,255,0))
        out.paste(white,(0,0),ImageChops_invert(mask))
        return out

    def ImageChops_invert(m):
        from PIL import ImageChops
        return ImageChops.invert(m)

    densities={'mdpi':48,'hdpi':72,'xhdpi':96,'xxhdpi':144,'xxxhdpi':192}
    for den,px in densities.items():
        icon=compose(px*2).resize((px,px),Image.Resampling.LANCZOS)
        p=os.path.join(ROOT,f'android/app/src/main/res/mipmap-{den}/ic_launcher.png')
        os.makedirs(os.path.dirname(p),exist_ok=True); icon.save(p)
        round_mask(icon).save(os.path.join(os.path.dirname(p),'ic_launcher_round.png'))
        print('wrote mipmap-'+den, px)

    for name,px in [('app_icon.png',1024),('play_store_icon.png',512)]:
        compose(px).save(os.path.join(ROOT,'assets/branding',name))
        print('wrote assets/branding/'+name, px)

    # iOSAppIcon
    ios_sizes={'icon-20@2x.png':40,'icon-20@3x.png':60,'icon-29@2x.png':58,
               'icon-29@3x.png':87,'icon-40@2x.png':80,'icon-40@3x.png':120,
               'icon-60@2x.png':120,'icon-60@3x.png':180,'icon-1024.png':1024}
    ios_dir=os.path.join(ROOT,'ios/Runner/Assets.xcassets/AppIcon.appiconset')
    os.makedirs(ios_dir,exist_ok=True)
    for name,px in ios_sizes.items():
        compose(px).save(os.path.join(ios_dir,name))
    print('wrote iOS icons:', len(ios_sizes))



if __name__ == '__main__':
    main()
