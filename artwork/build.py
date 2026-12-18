"""Generate the shared, self-contained product meshes at packaging time.

Coordinate system: X along the ear-to-ear axis, Y up. Each section is a
closed ring, and neighbouring rings form a smooth surface. All geometry is
authored here. Only the indexed meshes and finish data ship in the app.
"""
import base64
import collections
import json
import math
import struct
import sys
from pathlib import Path
from math import cos, sin, pi

# Body, pads, hardware, mic trim. The shades are display approximations.
FINISHES = {
    'black': ('Black', 'Чёрный', '393a40', '242429', '595a60', 'bfa078'),
    'silver': ('Platinum silver', 'Платиновый', 'd4cfc5', 'b9b3a9', 'a49c93', '997850'),
    'blue': ('Midnight blue', 'Тёмно-синий', '354562', '202b41', '536584', 'cfaa74'),
    'pink': ('Smoky pink', 'Дымчатый розовый', 'cfb1b1', 'b99a9d', 'a68080', '986755'),
    'sandpink': ('Sand pink', 'Песочно-розовый', 'ddb8b4', 'c69d99', 'b78f88', '955f53'),
    'sand': ('Sandstone', 'Песочный', 'b79a83', '977964', '947661', '644934'),
    'white': ('Silent white', 'Белый', 'f1f0eb', 'd5d4ce', 'c1bdb5', 'ae875d'),
    'beige': ('Beige', 'Бежевый', 'd6c6af', 'ae9b84', 'b0a393', '876844'),
    'gold': ('Champagne gold', 'Шампань', 'd0bfa5', 'ae9b86', 'bfa98d', '806245'),
    'platinum': ('Platinum', 'Платина', 'e2ded6', 'c7bfb4', 'b7afa2', '92846d'),
}
# Keys are the same device names the two clients use, independent of Bluetooth IDs.
MODELS = {
    'MDR-1000X':   (1, 'black beige'),
    'WH-1000XM2':  (2, 'black gold'),
    'WH-1000XM3':  (3, 'black silver'),
    'WH-1000XM4':  (4, 'black silver blue white'),
    'WH-1000XM5':  (5, 'black silver blue pink'),
    'WH-1000XM6':  (6, 'black silver blue sandpink sand'),
    'WH-1000XX':   (7, 'black platinum'),
}


def finish(key, model):
    en, ru, body, pad, metal, trim = FINISHES[key]
    if key == 'black':
        if model <= 2:
            metal, trim = '83858a', 'b7b9b9'
        elif model <= 4:
            trim = 'd7834d' if model == 3 else 'c99065'
        elif model == 6:
            metal = '888990'
        elif model == 7:
            metal, trim = '878580', 'c6b797'
    return dict(id=key, en=en, ru=ru, colors=dict(body=int(body, 16), pad=int(pad, 16),
                metal=int(metal, 16), trim=int(trim, 16), well=0x141519, port=0x090a0d))


def sub(a, b):
    return (a[0]-b[0], a[1]-b[1], a[2]-b[2])


def cross(a, b):
    return (a[1]*b[2]-a[2]*b[1], a[2]*b[0]-a[0]*b[2], a[0]*b[1]-a[1]*b[0])


def unit(v):
    scale = 1 / math.sqrt(sum(w*w for w in v))
    return tuple(x * scale for x in v)


def curve(v, exponent):
    return math.copysign(abs(v) ** exponent, v)


def circle(n):
    return [2*pi*k/n for k in range(n)]


def b64(data):
    return base64.b64encode(data).decode('ascii')


class Mesh:
    def __init__(self):
        self.parts = collections.defaultdict(lambda: (bytearray(), bytearray()))
        self.mirror = False

    def surface(self, material, rows):
        points, triangles = self.parts[material]
        n = len(rows[0])
        for sign in ([1, -1] if self.mirror else [1]):
            base = len(points) // 24
            for i, row in enumerate(rows):
                for j, (x, y, z) in enumerate(row):
                    a = sub(row[(j+1) % n], row[j-1])
                    b = sub(rows[min(i+1, len(rows)-1)][j], rows[max(0, i-1)][j])
                    u, v, w = unit(cross(a, b))
                    points.extend(struct.pack('<6f', sign*x, y, z, sign*u, v, w))
                    if i:
                        l = base + (i-1)*n
                        p, q = l+j, l+(j+1) % n
                        if sign < 0:
                            p, q = q, p
                        triangles.extend(struct.pack('<6H', p, q, p+n, p+n, q, q+n))

    def bar(self, material, start, end, r, depth, power=.56, segments=20):
        # Elliptical sliders, soft rectangular hinges and capsule-shaped slots.
        axis = unit(sub(end, start))
        ref = (1, 0, 0) if abs(axis[0]) < .90 else (0, 1, 0)
        v = unit(cross(axis, ref))
        u = cross(v, axis)
        rows = []
        for f, size in [(0, .001), (0, .80), (.08, 1), (.92, 1), (1, .80), (1, .001)]:
            center = tuple(a+(b-a)*f for a, b in zip(start, end))
            row = []
            for t in circle(segments):
                x = r*size*curve(cos(t), power)
                z = depth*size*curve(sin(t), power)
                row.append(tuple(center[k]+x*u[k]+z*v[k] for k in range(3)))
            rows.append(row)
        self.surface(material, rows)

    def export(self):
        return [dict(material=name, vertices=b64(points), indices=b64(triangles))
                for name, (points, triangles) in self.parts.items()]


# Crown span, band thickness, half-width, cup height and width radii,
# cup inclination and shell corner exponent. The last entry is the 1000XX.
DIMENSIONS = {
    1: (1.63, .112, .335, 1.01, .800, .245, .91),
    2: (1.61, .124, .350, 1.00, .812, .248, .92),
    3: (1.59, .146, .323, 1.00, .815, .264, .97),
    4: (1.57, .138, .309, 1.01, .836, .231, .92),
    5: (1.49, .142, .191, 1.02, .807, .184, .96),
    6: (1.55, .136, .276, .997, .850, .198, .89),
    7: (1.58, .160, .368, 1.04, .870, .190, .86),
}


def build(model):
    m = Mesh()
    span, thick, depth, height, width, tilt, exponent = DIMENSIONS[model]
    classic = model <= 4
    top = .52 if classic else .41
    # The crown narrows toward the telescopic sliders on the newer generations.
    def band(t):
        theta = pi * t
        taper = 1-(.34 if model in (6, 7) else .1)*abs(cos(theta))**6
        shape = .65 if classic or model == 7 else .96
        return [((span + thick*curve(cos(b), shape))*cos(theta),
                 top+(2.19-top+thick*curve(cos(b), shape))*sin(theta),
                 -depth*taper*curve(sin(b), shape)) for b in circle(28)]
    m.surface('pad', [band(i/84) for i in range(85)])
    if model in (1, 2, 7):
        # Exposed stainless spine on the wide crown, older split headband end rails.
        for sign in (-1, 1):
            end = .5 if model == 7 else (.142 if model == 1 else .095)
            rows = []
            for i in range(39):
                a = pi*end*i/38
                if sign < 0:
                    a = pi-a
                rows.append([((span+thick+.022*cos(t))*cos(a),top+(2.19-top+thick+.022*cos(t))*sin(a),
                              -sign*depth*.58*sin(t)) for t in circle(12)])
            m.surface('metal', rows)
    m.mirror = True
    # Cup-local X faces out. The pad is inset, with a dark mesh inside its opening.
    def cup(x, y, z):
        return (1.235 + x*cos(tilt) + y*sin(tilt), -1.02 - x*sin(tilt) + y*cos(tilt), z)

    def oval(material, profile, n=64, crease=False):
        rows = []
        for x, scale in profile:
            ring = []
            for a in circle(n):
                y = curve(cos(a), exponent)
                z = curve(sin(a), exponent)
                grain = (.004*sin(43*a) + .002*cos(29*a)) if crease else 0
                # Slightly fuller lower half on the two stepless designs.
                taper = 1 - (.062 if model == 5 else .026)*y
                ring.append(cup(x+grain, height*scale*y, width*scale*z*taper))
            rows.append(ring)
        m.surface(material, rows[::-1] if crease else rows)

    pad = {1:.46, 2:.48, 3:.51, 4:.55, 5:.51, 6:.535, 7:.58}[model]
    oval('well', [(-.245, .001), (-.249, .43), (-.242, .54)])
    oval('pad', [(-.19, .955), (-.32, .994), (-pad+.095, .986), (-pad+.038, .95),
                 (-pad+.006, .86), (-pad, .75), (-pad+.02, .64), (-pad+.056, .565),
                 (-pad+.105, .52), (-.30, .488), (-.219, .47)], 96, True)
    oval('pad', [(-.238, .991), (-.204, .989), (-.18, .961)])
    oval('well', [(-.217, .965), (-.198, .993), (-.155, .986)])
    oval('body', [(-.20, .92), (-.169, .998), (-.128, 1), (-.01, 1), (.016, .973)])
    oval('metal' if model in (1, 7) else 'well', [(-.012, .978), (.015, .988), (.06, .982)])

    if classic:
        # Distinct stepped, brushed, domed and matte touch panels.
        rim, lip, face = {1:(.20,.85,.39), 2:(.235,.87,.415),
                          3:(.265,.84,.452), 4:(.235,.89,.394)}[model]
        oval('body', [(.022, .957), (.05, 1), (.11, .986), (rim, .923), (rim+.045, lip)])
        oval('metal' if model <= 2 else 'pad', [(rim+.014, lip), (rim+.055, lip+.004), (rim+.092, lip-.04), (rim+.086, lip-.125)])
        oval('pad' if model == 1 else 'body', [(rim+.039, lip-.046), (rim+.097, lip-.042),
             (face-.024, .715), (face, .54), (face+.012, .32), (face+.017, .001)])
        # Fork running down both sides of the earcup to the swivel.
        def fork(t):
            r = .948
            a = 1.56*t
            x = .154 + .07*cos(a)
            return [cup(x+.078*curve(cos(b),.60), (r*height+.066*curve(sin(b),.60))*cos(a),
                        (r*width+.066*curve(sin(b),.60))*sin(a)) for b in circle(16)]
        m.surface('body', [fork(i/26) for i in range(-26,27)])
        for k in [-1, 1]:
            m.bar('metal',cup(.15,.024,k*width*.91),cup(.15,.024,k*(width+.018)),.076,.076,1)
        # Recessed microphone on the upper edge, copper surround on XM3/4.
        if model >= 3:
            x = face-.015
            for color, off, radius in [('trim',0,.056),('port',.017,.030)]:
                m.bar(color,cup(x+.041+off,.467,0),cup(x-.013+off,.707,0),.023,radius,.82)
        else:
            m.bar('port', cup(face+.008,.54,-.068),cup(face+.008,.54,.068),.015,.026)
        m.bar('body',(span,.36,0),(span,top+.035,0),thick+.004,depth*1.01)
        m.bar('metal',(span,.168,0),(span,.38,0),.07,depth*.73)
        m.bar('well',(span,.145,0),(span,.196,0),.092,depth*.8)
        m.bar('body',cup(.205,.756,0),(span,.17,0),.108,depth*.9)
        m.bar('metal' if model<3 else 'body',(span,.052,-depth*.92),(span,.052,depth*.92),.096,.092,1)
    else:
        if model == 5:
            oval('body', [(.028,.96),(.045,1),(.12,1),(.217,.968),(.304,.91),
                          (.364,.815),(.395,.66),(.41,.46),(.418,.001)])
        elif model == 6:
            oval('body', [(.024,.976),(.048,1),(.14,1),(.244,.985),(.322,.923),
                          (.358,.84),(.379,.76),(.403,.58),(.422,.32),(.428,.001)])
        else:
            oval('metal', [(.012,.98),(.07,1.005),(.145,1.002),(.18,.979)])
            oval('body', [(.16,.971),(.225,.982),(.36,.918),(.4,.806),(.432,.67),(.445,.001)])
        # Joint with the solid top of the cup. XM5 has no folding knuckle.
        d = depth*(.66 if model != 5 else .9)
        m.bar('body',(span,.306,0),(span,.448,0),thick+.009,d*1.05,.8)
        m.bar('well',(span,.282,0),(span,.318,0),.109,d*.86,1)
        m.bar('metal' if model == 7 else 'body',(span,.018,0),(span,.298,0),.091,.108,1)
        if model != 5:
            m.bar('metal',(span,.064,-.19),(span,.064,.19),.116,.114,1,28)
            m.bar('body',(span,.064,-.198),(span,.064,.198),.075,.075,1)
        m.bar('body',cup(.164,.716,0),(span,.036,0),.103,.142 if model==5 else .168,.68)
        # Slits on the leading/trailing edge and a row of top microphone ports.
        for k in [-1,1]:
            for y in ([-.04] if model==5 else [-.10,.17]):
                z = width*(.99 if model!=7 else 1)
                m.bar('port',cup(.111,y-.073,k*z),cup(.111,y+.073,k*z),.024,.018,.85,12)
        for k in [-1,1]:
            for i in range(3 if model==6 else 1):
                y=.71-.066*i
                z=k*(.419+.053*i)
                x=.358 if model==5 else (.366 if model==6 else .404)
                m.bar('well',cup(x-.016,y,z),cup(x+.009,y,z),.018,.018,1,10)
    # Manufacturer lettering down the outer slider, drawn as small raised strokes.
    glyphs = [[(1,0),(0,0),(0,1),(1,1),(1,2),(0,2)],
              [(0,0),(1,0),(1,2),(0,2),(0,0)],
              [(0,2),(0,0),(1,2),(1,0)],
              [(0,0),(.5,1),(1,0),(.5,1),(.5,2)]]
    if classic:
        m.bar('body', (span,.18,0), (span,.49,0), thick+.007, depth*.80)
    m.mirror = False
    for side in (-1, 1):
        for i, strokes in enumerate(glyphs):
            def letter(x, y):
                if classic:
                    return (side*(span+thick+.009), .436-(1.55*i+x)*.041, .053*side*(y-1))
                return (side*(span+.091), .263-(1.55*i+x)*.030, .034*side*(y-1))
            for a,b in zip(strokes, strokes[1:]):
                m.bar('trim',letter(*a),letter(*b),.006,.007,.6,6)

    # Controls on the left and charging socket on the right.
    def left(x,y,z):
        x,y,z = cup(x,y,z)
        return (-x,y,z)
    for z in (.14, -.13):
        m.bar('metal',left(-.07,-.954,z),left(-.07,-height-.012,z),.041,.09,.65,16)
    m.bar('port',cup(-.07,-.982,.045),cup(-.07,-height-.012,.045),.024,.071,.7,16)
    return m.export()


# Small in-ear products are shown above the case. Vary shell, tip, stem, vents
# and case proportions by family. Models are illustrative, not CAD scans.
PODS = {
    'AirPods': 'classic', 'AirPods 1': 'classic', 'AirPods 2': 'classic',
    'AirPods 3': 'short', 'AirPods 4': 'open', 'AirPods 4 ANC': 'anc', 'AirPods 5': 'anc',
    'AirPods Pro': 'in-ear', 'AirPods Pro 2': 'pro', 'AirPods Pro 3': 'pro3',
    'AirPods Max': 'max', 'AirPods Max 2': 'max', 'Universal': 'generic',
}


def shell(m, mat, center, radii, exponent=1, twist=0, angle=0):
    # Swept superellipsoid with normals calculated in the final basis.
    rows = []
    for i in range(29):
        a = (i/28-.5)*(pi-.0004)
        y = radii[1]*curve(sin(a), exponent)
        row = []
        for b in circle(48):
            x = radii[0]*curve(cos(a)*cos(b), exponent)
            z = -radii[2]*curve(cos(a)*sin(b), exponent)
            x, z = x*cos(twist)+z*sin(twist), z*cos(twist)-x*sin(twist)
            row.append((center[0]+x*cos(angle)-y*sin(angle), center[1]+x*sin(angle)+y*cos(angle), center[2]+z))
        rows.append(row)
    m.surface(mat,rows)


def earbuds(shape):
    m = Mesh()
    classic = shape == 'classic'
    pro = shape in ('pro','in-ear','pro3')
    h = .95 if classic else .82
    w = 1.10 if classic else 1.62 if pro else 1.40
    y = -1.20
    # Rounded case, lid seam, status LED, hinge, port and small grille.
    shell(m,'body',(0,y,0),(w,h,.64),.52)
    shell(m,'pad',(0,y+.275,0),(w*.996,.018,.641),.45)
    shell(m,'well',(0,y+.05,.641),(.056,.056,.012))
    shell(m,'trim',(0,y+.05,.65),(.039,.039,.009))
    shell(m,'metal',(0,y+.245,-.635),(.59,.078,.018),.35)
    shell(m,'port',(0,y-h,.01),(.208,.018,.064),.64)
    if shape in ('anc','pro','pro3'):
        for i in range(3):
            shell(m,'well',(.50+i*.10,y-h+.012,0),(.027,.02,.027))
    m.mirror = True
    b = 1.49
    x = .89 if pro else .81
    angle = .24 if pro else .29
    # Stem runs outward from the acoustic body. Metal charging contact at foot.
    top = (x+.26,b-.01,-.06)
    bottom = (x+.26+(.40 if classic else .33), .00 if classic else .21, -.16)
    m.bar('body',bottom,top,.185,.20,.89,36)
    shell(m,'body',top,(.21,.26,.23))
    shell(m,'metal',bottom,(.179,.067,.196),.69,angle=angle)
    shell(m,'port',(bottom[0]+.015,bottom[1]-.061,bottom[2]),(.072,.016,.076),angle=angle)
    # Force sensor and upper microphone.
    if not classic:
        shell(m,'metal',(x+.44,.91,.075),(.076,.23,.012),.82,angle=angle)
    radius = .43 if classic else .53
    shell(m,'body',(x,b,0),(radius+.06,radius,.49),.93,angle=angle)
    if pro:
        shell(m,'pad',(x-.416,b-.138,.22),(.276,.306,.264),.79,twist=-.85,angle=angle)
        shell(m,'body',(x-.437,b-.16,.255),(.284,.318,.266),.78,twist=-.85,angle=angle)
        shell(m,'well',(x-.606,b-.218,.43),(.119,.143,.032),.85,twist=-.78,angle=angle)
    else:
        shell(m,'body',(x-.216,b-.09,.19),(.301,.338,.354),.92,twist=-.68,angle=angle)
        shell(m,'port',(x-.355,b-.145,.489),(.157,.187,.034),.86,twist=-.52,angle=angle)
        shell(m,'well',(x-.362,b-.145,.511),(.137,.165,.022),.86,twist=-.52,angle=angle)
    shell(m,'well',(x+.186,b+.132,.441),(.083,.164,.035),.83,twist=.26,angle=.66)
    shell(m,'port',(x+.25,b+.224,-.379),(.10,.169,.045),.76,twist=-.52,angle=.68)
    shell(m,'well',(x+.41,b-.1,.28),(.043,.047,.03))
    if shape not in ('classic','short'):
        shell(m,'port',(x-.045,b+radius-.017,0),(.153,.027,.072),.76)
    return m.export()


def overear(maximum):
    m = Mesh()
    # Broad suspended crown, two round rails and telescopic stems.
    span = 1.60
    for z in (-.31,.31):
        rows = []
        for i in range(65):
            t = pi*i/64
            rows.append([((span+.082*cos(b))*cos(t),.48+(1.71+.082*cos(b))*sin(t),z-.082*sin(b)) for b in circle(16)])
        m.surface('body',rows)
    rows = []
    for i in range(65):
        t = pi*i/64
        rows.append([((span+.05*curve(cos(b),.6))*cos(t),
                      .48+(1.56+.15*abs(cos(t))+.055*curve(cos(b),.6)+.15*sin(b)**2)*sin(t),
                      -.325*sin(b)) for b in circle(32)])
    m.surface('pad',rows)
    m.mirror = True
    m.bar('body',(span,.36,0),(span,.62,0),.34,.097)
    m.bar('metal',(span,.04,0),(span,.46,0),.065,.065,1)
    angle = -.13
    shell(m,'body',(1.6,-.99,0),(.30,1.12,.91),.54,angle=angle)
    shell(m,'metal',(1.331,-1.03,0),(.096,1.04,.861),.55,angle=angle)
    shell(m,'pad',(1.119,-1.059,0),(.233,1.06,.877),.59,angle=angle)
    shell(m,'well',(.915,-1.079,0),(.066,.720,.553),.75,angle=angle)
    shell(m,'port',(1.554,-1.992,.392),(.08,.03,.19),.65)
    if maximum:
        m.mirror = False
        shell(m,'metal',(1.719,.105,.414),(.105,.077,.105),.54)
        shell(m,'trim',(1.719,.097,-.418),(.089,.043,.202),.64)
    return m.export()


def other_model(name,shape):
    if shape in ('max','generic'):
        colors = 'black silver blue pink' if shape == 'max' else 'black silver'
        return dict(name=name,finishes=[finish(key,5) for key in colors.split()],parts=overear(shape=='max'))
    porcelain = dict(id='white',en='White',ru='Белый',
                     colors=dict(body=0xEAECEF,pad=0x9B9EA6,metal=0xB9BECB,trim=0x47D579,well=0x303239,port=0x101218))
    return dict(name=name,finishes=[porcelain],parts=earbuds(shape))


def generate(directory):
    directory.mkdir(exist_ok=True, parents=True)
    for name, shape in PODS.items():
        scene = other_model(name,shape)
        (directory/(name+'.json')).write_text(json.dumps(scene, separators=(',', ':')), encoding='utf8')
    for name, (model, finishes) in MODELS.items():
        scene = dict(name=name, finishes=[finish(key, model) for key in finishes.split()], parts=build(model))
        (directory/(name+'.json')).write_text(json.dumps(scene, separators=(',', ':')), encoding='utf8')


if __name__ == '__main__':
    generate(Path(sys.argv[1]))
