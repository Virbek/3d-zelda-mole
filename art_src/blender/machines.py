# Trois machines dessinées par l'utilisateur (croquis 2026-11-28) qui
# remplacent les insectes :
#   - Drone   : boîtier à rotor en étoile (remplace la guêpe, tireur)
#   - Digger  : chenillard à bras-pioche (remplace le lucane, mêlée)
#   - Dozer   : chenillard qui pousse un gros boulet (remplace le bousier, chargeur)
# Langage commun : chenilles en pilules, yeux sur tiges façon escargot,
# tôle rouillée, rayures de danger, yeux cyan (machine active).
#
#   blender -b -P art_src/blender/machines.py                 # .blend + aperçus
#   blender -b -P art_src/blender/machines.py -- --export     # + Asset/Model/Enemy/machines.glb
#
# Origine au sol, avant en -Z (repère Godot). Pivots prévus pour l'intégration :
#   Drone  : Body (flotte), Rotor, Claw_L / Claw_R (pinces), Crate (caisse lancée)
#   Digger : Arm (base de la queue arrière), Forearm (milieu), Pick (poignet), DgEyeStalk_L / _R
#   Dozer  : Blade (lame de poussée), DzEyeStalk_L / _R
# Matériaux : rust, rust_dark, steel, steel_dark, steel_light, hazard, tread, wood, wood_dark
#             grime, dust, oil (taches de saleté collées par grime())
# Matériau lumineux : eye

import math
import os
import sys

import bmesh
import bpy

sys.path.insert(0, os.path.dirname(__file__))
from toonkit import *  # noqa: E402,F401,F403
import toonkit  # noqa: E402
from mathutils import Vector  # noqa: E402

toonkit.PREVIEW.update({
    "rust": "#a8622f", "rust_dark": "#6e3a1e",
    "steel": "#8a8d8f", "steel_dark": "#4a4c4b", "steel_light": "#c7c7cc",
    "hazard": "#e0a23a", "tread": "#2b2622", "eye": "#5fe1ff",
    "sand": "#d9b77a", "wood": "#9a6a38", "wood_dark": "#5a3a1e",
    "grime": "#4a3324", "dust": "#c9a46a", "oil": "#221c18",
})
toonkit.SMOOTH = True


def rounded(name, center, half, mat, parent, power=0.5, segs=14, rings=10):
    return blob(name, center, half, mat, parent, segs, rings, boxy(half, power))


def cube(name, center, half, mat, parent, rot=(0.0, 0.0, 0.0)):
    """Boîte à arêtes vives (plaque, dent de chenille). rot en degrés, repère Godot."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=2.0)
    hx, hy, hz = half
    for v in bm.verts:
        v.co = Vector((v.co.x * hx, v.co.y * hz, v.co.z * hy))
    old = toonkit.SMOOTH
    toonkit.SMOOTH = False
    obj = finish(name, bm, [mat], parent, g(*center))
    toonkit.SMOOTH = old
    rx, ry, rz = rot
    # Godot (x, y, z) -> Blender (x, -z, y)
    obj.rotation_euler = (math.radians(rx), math.radians(-rz), math.radians(ry))
    return obj


def track(name, parent, x, z0, z1, h, w, mat_body="tread"):
    """Chenille en pilule sur le flanc x, galets et crampons."""
    zc = (z0 + z1) / 2
    half_len = (z1 - z0) / 2
    rounded(f"{name}_belt", (x, h, zc), (w, h, half_len), mat_body, parent, 0.35, 16, 10)
    side = 1.0 if x > 0 else -1.0
    n = 4
    for i in range(n):
        z = z0 + h * 0.9 + (z1 - z0 - h * 1.8) * i / (n - 1)
        disk(f"{name}_wheel_{i}", (x + w * 0.85 * side, h, z), (0.04 * side, 0.0, 0.0), h * 0.62, 0.05, "steel", parent, 12)
        disk(f"{name}_hub_{i}", (x + w * 1.05 * side, h, z), (0.02 * side, 0.0, 0.0), h * 0.22, 0.03, "rust_dark", parent, 8)
    # Crampons sur le dessus
    m = 7
    for i in range(m):
        z = z0 + 0.08 + (z1 - z0 - 0.16) * i / (m - 1)
        cube(f"{name}_cleat_{i}", (x, h * 2.0, z), (w * 0.95, 0.018, 0.03), "steel_dark", parent)


def crescent(name, parent, center_yz, radius, a0, a1, width, thick, offset, mat, n=16):
    """Lame en croissant dans le plan YZ (repère Godot) : arc de a0 à a1 degrés
    (0 = +Z, 90 = +Y), largeur et épaisseur qui s'affinent jusqu'à la pointe.
    offset décale l'arc vers l'extérieur (fil de lame)."""
    cy, cz = center_yz
    bm = bmesh.new()
    rings = []
    for i in range(n + 1):
        t = i / n
        a = math.radians(a0 + (a1 - a0) * t)
        w = width * (1.0 - t) ** 0.8 + 0.004
        th = thick * (1.0 - 0.6 * t)
        ro, ri = radius + offset + w / 2, radius + offset - w / 2
        ring = []
        for (r, x) in ((ro, th), (ro, -th), (ri, -th), (ri, th)):
            ring.append(bm.verts.new(g(x, cy + r * math.sin(a), cz + r * math.cos(a))))
        rings.append(ring)
    for ra, rb in zip(rings, rings[1:]):
        for k in range(4):
            j = (k + 1) % 4
            bm.faces.new((ra[k], ra[j], rb[j], rb[k]))
    bm.faces.new(rings[0])
    bm.faces.new(list(reversed(rings[-1])))
    old = toonkit.SMOOTH
    toonkit.SMOOTH = False
    obj = finish(name, bm, [mat], parent)
    toonkit.SMOOTH = old
    return obj


def moldboard(name, parent, half_w, y0, y1, z0, curl, thick, mat, front=False, n=8):
    """Lame bombée (repère Godot) : de y0 à y1, le haut s'enroule vers l'avant
    de `curl`. front : simple plaque posée devant (z décalé de -thick)."""
    bm = bmesh.new()
    rows = []
    for i in range(n + 1):
        t = i / n
        y = y0 + (y1 - y0) * t
        z = z0 - curl * t * t - (0.03 if front else 0.0)
        rows.append([bm.verts.new(g(x, y, zz)) for (x, zz) in
                     ((-half_w, z), (half_w, z), (half_w, z + thick), (-half_w, z + thick))])
    for ra, rb in zip(rows, rows[1:]):
        for k in range(4):
            j = (k + 1) % 4
            bm.faces.new((ra[k], ra[j], rb[j], rb[k]))
    bm.faces.new(rows[0])
    bm.faces.new(list(reversed(rows[-1])))
    old = toonkit.SMOOTH
    toonkit.SMOOTH = False
    obj = finish(name, bm, [mat], parent)
    toonkit.SMOOTH = old
    return obj


def eye_stalk(name, parent, base, tip, r=0.07):
    """Œil sur tige façon escargot : boule de tôle, lentille cyan vers l'avant."""
    piv = empty(name, g(*base), parent)
    t = (tip[0] - base[0], tip[1] - base[1], tip[2] - base[2])
    limb(f"{name}_stem", (0.0, 0.0, 0.0), t, 0.022, "steel_dark", piv, 6)
    blob(f"{name}_ball", t, (r, r, r), "steel", piv, 12, 8)
    # Paupière rouillée (regard dur)
    rounded(f"{name}_lid", (t[0], t[1] + r * 0.45, t[2] - r * 0.15), (r * 1.08, r * 0.45, r * 0.95), "rust_dark", piv, 0.6, 10, 6)
    disk(f"{name}_lens", (t[0], t[1] - r * 0.1, t[2] - r * 0.92), (0.0, 0.0, -0.02), r * 0.5, 0.02, "eye", piv, 10)
    return piv


def hazard_stripes(name, parent, center, half, n, along="x"):
    """Bande jaune avec chevrons sombres."""
    cube(f"{name}_band", center, half, "hazard", parent)
    cx, cy, cz = center
    hx, hy, hz = half
    for i in range(n):
        t = -1.0 + 2.0 * (i + 0.5) / n
        if along == "x":
            cube(f"{name}_s{i}", (cx + t * hx, cy, cz - hz * 0.2), (hx / n * 0.35, hy * 1.02, hz * 0.85), "tread", parent, (0.0, 0.0, 35.0))
        else:
            cube(f"{name}_s{i}", (cx, cy, cz + t * hz), (hx * 0.85, hy * 1.02, hz / n * 0.35), "tread", parent, (35.0, 0.0, 0.0))


# ------------------------------------------------------------------ DRONE (tireur)

def build_drone(at: Vector) -> None:
    root = empty("Drone", at)
    body = empty("Body", g(0.0, 1.0, 0.0), root)

    # Boîtier carré, jupe de tôle inclinée tout autour (croquis : polygone autour)
    rounded("Dr_box", (0.0, 0.0, 0.0), (0.22, 0.2, 0.22), "rust", body, 0.25, 12, 8)
    skirt = lathe([(0.25, -0.2), (0.34, -0.02), (0.31, -0.02), (0.22, -0.2)], segs=4, closed=True, a0=45.0, a1=405.0)
    old = toonkit.SMOOTH
    toonkit.SMOOTH = False
    finish("Dr_skirt", skirt, ["rust_dark"], body)
    toonkit.SMOOTH = old
    # Trappe avant (rectangle du croquis) + lentille
    cube("Dr_hatch", (0.0, 0.0, -0.225), (0.13, 0.14, 0.012), "steel_dark", body)
    disk("Dr_lens_rim", (0.0, 0.03, -0.24), (0.0, 0.0, -0.03), 0.075, 0.03, "steel", body, 14)
    disk("Dr_lens", (0.0, 0.03, -0.258), (0.0, 0.0, -0.01), 0.05, 0.01, "eye", body, 14)
    for x in (-0.09, 0.09):
        for y in (-0.1, 0.1):
            blob(f"Dr_rivet_{x:+.2f}_{y:+.2f}", (x, y, -0.235), (0.015, 0.015, 0.015), "steel_light", body, 6, 4)
    hazard_stripes("Dr_haz", body, (0.0, -0.17, -0.224), (0.2, 0.025, 0.01), 4)

    # Collier + mât (croquis : anneau sur le dessus, tige)
    disk("Dr_collar", (0.0, 0.23, 0.0), (0.0, 0.06, 0.0), 0.13, 0.06, "steel_dark", body, 14)
    disk("Dr_collar_top", (0.0, 0.27, 0.0), (0.0, 0.02, 0.0), 0.09, 0.02, "steel", body, 14)
    limb("Dr_mast", (0.0, 0.27, 0.0), (0.0, 0.5, 0.0), 0.03, "steel", body, 8)

    # Rotor en étoile : 4 grandes pales + 4 petites
    rotor = empty("Rotor", g(0.0, 0.52, 0.0), body)
    blob("Dr_hub", (0.0, 0.0, 0.0), (0.06, 0.04, 0.06), "rust_dark", rotor, 10, 6)
    for i in range(8):
        a = 360.0 * i / 8 + 10.0
        long = i % 2 == 0
        L = 0.62 if long else 0.34
        ar = math.radians(a)
        cx, cz = math.sin(ar) * L / 2, -math.cos(ar) * L / 2
        cube(f"Dr_blade_{i}", (cx, 0.0, cz), (0.04 if long else 0.03, 0.008, L / 2), "steel_light", rotor, (8.0 if long else 4.0, a, 0.0))
        if long:
            tx, tz = math.sin(ar) * (L - 0.05), -math.cos(ar) * (L - 0.05)
            cube(f"Dr_tip_{i}", (tx, 0.0, tz), (0.042, 0.01, 0.05), "hazard", rotor, (8.0, a, 0.0))

    # Pinces sous le ventre (pivots Claw_L / Claw_R : s'écartent pour lâcher)
    plate = cube("Dr_claw_plate", (0.0, -0.21, 0.0), (0.16, 0.025, 0.12), "steel_dark", body)
    for side, s in ((-1.0, "L"), (1.0, "R")):
        claw = empty(f"Claw_{s}", g(0.12 * side, -0.22, 0.0), body)
        blob(f"Dr_claw_joint_{s}", (0.0, 0.0, 0.0), (0.045, 0.045, 0.1), "rust_dark", claw, 10, 6)
        for k, z in enumerate((-0.09, 0.09)):
            elbow = (0.14 * side, -0.1, z)
            end = (0.1 * side, -0.48, z)
            hook = (0.0 * side, -0.56, z)
            limb(f"Dr_claw_up_{s}{k}", (0.0, 0.0, z), elbow, 0.026, "steel", claw, 8)
            blob(f"Dr_claw_knuckle_{s}{k}", elbow, (0.035, 0.035, 0.035), "rust_dark", claw, 8, 6)
            limb(f"Dr_claw_down_{s}{k}", elbow, end, 0.024, "steel", claw, 8)
            cone(f"Dr_claw_hook_{s}{k}", end, hook, 0.026, "steel_light", claw, 6)
        limb(f"Dr_claw_bar_{s}", (0.13 * side, -0.12, -0.09), (0.13 * side, -0.12, 0.09), 0.018, "steel_dark", claw, 6)

    # Caisse portée (nœud Crate : c'est elle qui est lâchée sur le joueur)
    crate = empty("Crate", g(0.0, -0.55, 0.0), body)
    h = 0.17
    cube("Dr_crate", (0.0, 0.0, 0.0), (h, h, h), "wood", crate)
    for ax in range(3):
        for a in (-1.0, 1.0):
            for b in (-1.0, 1.0):
                # 12 arêtes renforcées
                c = [0.0, 0.0, 0.0]
                hh = [0.022, 0.022, 0.022]
                c[(ax + 1) % 3] = a * h
                c[(ax + 2) % 3] = b * h
                hh[ax] = h + 0.02
                cube(f"Dr_crate_edge_{ax}{a:+.0f}{b:+.0f}", tuple(c), tuple(hh), "wood_dark", crate)
    for side in (-1.0, 1.0):
        # Croix de Saint-André sur l'avant et l'arrière
        cube(f"Dr_crate_brace_{side:+.0f}", (0.0, 0.0, side * (h + 0.006)), (0.018, h * 1.3, 0.012), "wood_dark", crate, (0.0, 0.0, 45.0))
        cube(f"Dr_crate_brace2_{side:+.0f}", (0.0, 0.0, side * (h + 0.006)), (0.018, h * 1.3, 0.012), "wood_dark", crate, (0.0, 0.0, -45.0))
    hazard_stripes("Dr_crate_haz", crate, (0.0, 0.07, -(h + 0.012)), (0.12, 0.03, 0.006), 3)
    # Antenne
    limb("Dr_antenna", (0.12, 0.2, 0.15), (0.2, 0.42, 0.22), 0.01, "steel_dark", body, 5)
    blob("Dr_antenna_tip", (0.2, 0.43, 0.22), (0.022, 0.022, 0.022), "eye", body, 6, 4)


# ------------------------------------------------------------------ DIGGER (mêlée)

def build_digger(at: Vector) -> None:
    root = empty("Digger", at)

    for side in (-1.0, 1.0):
        track(f"Dg_track_{side:+.0f}", root, 0.36 * side, -0.55, 0.6, 0.15, 0.12)
    cube("Dg_chassis", (0.0, 0.3, 0.02), (0.26, 0.07, 0.48), "steel_dark", root)
    # Caisse en pilule (croquis : gros boudin sur la chenille)
    rounded("Dg_body", (0.0, 0.52, 0.08), (0.42, 0.18, 0.52), "rust", root, 0.45, 16, 10)
    cube("Dg_roof", (0.0, 0.7, 0.22), (0.3, 0.02, 0.28), "rust_dark", root)
    hazard_stripes("Dg_haz", root, (0.0, 0.5, 0.6), (0.36, 0.06, 0.02), 5)
    limb("Dg_exhaust", (0.3, 0.6, 0.42), (0.34, 0.95, 0.5), 0.04, "steel_dark", root, 8)
    disk("Dg_exhaust_cap", (0.34, 0.96, 0.5), (0.0, 0.02, 0.0), 0.055, 0.02, "rust_dark", root, 8)

    # Gueule avant : calandre à barreaux + crocs (traits verticaux du croquis)
    rounded("Dg_face", (0.0, 0.5, -0.46), (0.34, 0.15, 0.07), "steel_dark", root, 0.3, 12, 8)
    for i in range(5):
        x = -0.2 + 0.1 * i
        cube(f"Dg_grill_{i}", (x, 0.52, -0.535), (0.014, 0.1, 0.012), "steel_light", root)
    for i in range(4):
        x = -0.15 + 0.1 * i
        cone(f"Dg_fang_{i}", (x, 0.38, -0.5), (x, 0.24, -0.56), 0.035, "steel_light", root, 6)
    cube("Dg_bumper", (0.0, 0.34, -0.5), (0.36, 0.03, 0.05), "rust_dark", root)

    eye_stalk("DgEyeStalk_L", root, (-0.12, 0.66, -0.3), (-0.17, 0.98, -0.38))
    eye_stalk("DgEyeStalk_R", root, (0.12, 0.66, -0.3), (0.17, 0.98, -0.38))

    # Bras-queue à l'arrière (façon scorpion), pioche au bout, en deux
    # articulations : Arm à la base de la queue, Forearm au milieu. Au repos
    # la pioche est dressée bien haut au-dessus du dos ; à la frappe, Arm
    # bascule vers l'avant et Forearm se replie pour abattre la pioche au sol
    # devant la machine (rotation.x < 0 pour les deux).
    arm = empty("Arm", g(0.0, 0.62, 0.5), root)
    blob("Dg_tail_base", (0.0, 0.0, 0.0), (0.14, 0.12, 0.14), "rust_dark", arm, 14, 10)
    pts = [Vector(v) for v in ((0.0, 0.0, 0.0), (0.0, 0.5, 0.3), (0.0, 1.05, 0.4), (0.0, 1.62, 0.3), (0.0, 2.05, 0.0))]
    radii = [0.11, 0.1, 0.09, 0.08]
    elbow = pts[2]
    forearm = empty("Forearm", g(*elbow), arm)

    def at(v: Vector, i_seg: int):
        """Point de la queue dans le repère de son pivot."""
        return tuple(v - elbow) if i_seg >= 2 else tuple(v)

    for i in range(len(pts) - 1):
        par = forearm if i >= 2 else arm
        limb(f"Dg_tail_{i}", at(pts[i], i), at(pts[i + 1], i), radii[i], "rust" if i % 2 == 0 else "steel", par, 10)
        if i > 0:
            blob(f"Dg_tail_joint_{i}", at(pts[i], i), (0.1, 0.1, 0.1), "steel_dark", par, 12, 8)
            disk(f"Dg_tail_pin_{i}", at(pts[i], i), (0.24, 0.0, 0.0), 0.05, 0.24, "steel_light", par, 8)
    blob("Dg_elbow_big", (0.0, 0.0, 0.0), (0.12, 0.12, 0.12), "rust_dark", forearm, 12, 8)
    hazard_stripes("Dg_elbow_haz", forearm, (0.0, 0.0, 0.0), (0.13, 0.035, 0.035), 3)
    # Manche de la pioche (bois, poignée bandée), repère Forearm
    p3, p4 = pts[-1] - elbow, Vector((0.0, 2.2, -0.38)) - elbow
    blob("Dg_wrist", tuple(p3), (0.085, 0.085, 0.085), "steel_dark", forearm, 10, 8)
    # Poignet (pivot Pick) : la pioche s'incline pour planter sa pointe
    pick = empty("Pick", g(*p3), forearm)
    h0, h1 = Vector(), p4 - p3
    limb("Dg_handle", tuple(h0), tuple(h1), 0.05, "wood", pick, 8)
    for k in range(3):
        q = h0.lerp(h1, 0.2 + 0.2 * k)
        disk(f"Dg_grip_{k}", tuple(q), tuple(h1.normalized() * 0.03), 0.06, 0.03, "wood_dark", pick, 8)
    # Fer de la pioche : deux pointes courbes perpendiculaires au manche
    d = h1.normalized()
    head = h1 + d * 0.04
    R = 0.85
    c = head - d * R
    a_h = math.degrees(math.atan2(d.y, d.z))
    crescent("Dg_pick_point", pick, (c.y, c.z), R, a_h, a_h + 44.0, 0.19, 0.07, 0.0, "steel")
    crescent("Dg_pick_adze", pick, (c.y, c.z), R, a_h, a_h - 30.0, 0.19, 0.07, 0.0, "steel")
    crescent("Dg_pick_edge", pick, (c.y, c.z), R, a_h + 8.0, a_h + 42.0, 0.035, 0.035, -0.075, "steel_light")
    blob("Dg_pick_socket", tuple(head), (0.1, 0.11, 0.11), "rust_dark", pick, 10, 8)
    disk("Dg_pick_wedge", tuple(head + d * 0.07), tuple(d * 0.03), 0.05, 0.03, "steel_light", pick, 6)


# ------------------------------------------------------------------ DOZER (chargeur)

def build_dozer(at: Vector, preview_ball: bool) -> None:
    root = empty("Dozer", at)

    for side in (-1.0, 1.0):
        track(f"Dz_track_{side:+.0f}", root, 0.36 * side, -0.5, 0.72, 0.16, 0.13)
    cube("Dz_chassis", (0.0, 0.3, 0.1), (0.26, 0.07, 0.52), "steel_dark", root)
    # Deux boudins empilés (croquis) : caisse longue et basse
    rounded("Dz_body", (0.0, 0.5, 0.12), (0.44, 0.15, 0.62), "rust", root, 0.4, 16, 10)
    rounded("Dz_hump", (0.0, 0.64, 0.28), (0.3, 0.07, 0.4), "rust_dark", root, 0.4, 12, 8)
    hazard_stripes("Dz_haz", root, (0.0, 0.48, 0.74), (0.36, 0.06, 0.02), 5)
    for x in (-0.18, 0.18):
        limb(f"Dz_exhaust_{x:+.2f}", (x, 0.6, 0.55), (x * 1.1, 0.9, 0.62), 0.035, "steel_dark", root, 8)
    for i in range(4):
        cube(f"Dz_vent_{i}", (0.0, 0.715, 0.12 + 0.08 * i), (0.18, 0.008, 0.015), "steel_dark", root)

    eye_stalk("DzEyeStalk_L", root, (-0.14, 0.6, -0.3), (-0.19, 0.98, -0.36))
    eye_stalk("DzEyeStalk_R", root, (0.14, 0.6, -0.3), (0.19, 0.98, -0.36))

    # Grosse lame de poussée bombée, plus large que les chenilles
    blade = empty("Blade", g(0.0, 0.34, -0.45), root)
    for side in (-1.0, 1.0):
        limb(f"Dz_push_arm_{side:+.0f}", (0.26 * side, -0.08, 0.1), (0.3 * side, -0.04, -0.3), 0.055, "steel", blade, 8)
        blob(f"Dz_push_knuckle_{side:+.0f}", (0.3 * side, -0.04, -0.3), (0.07, 0.07, 0.07), "rust_dark", blade, 8, 6)
        limb(f"Dz_piston_{side:+.0f}", (0.14 * side, 0.26, 0.04), (0.16 * side, 0.18, -0.32), 0.035, "steel_dark", blade, 8)
        limb(f"Dz_rod_{side:+.0f}", (0.16 * side, 0.2, -0.2), (0.16 * side, 0.16, -0.36), 0.02, "steel_light", blade, 6)
    moldboard("Dz_plate", blade, 0.68, -0.33, 0.38, -0.36, 0.16, 0.06, "steel_dark")
    moldboard("Dz_plate_rust", blade, 0.5, -0.12, 0.2, -0.43, 0.12, 0.01, "rust", front=True)
    hazard_stripes("Dz_plate_haz", blade, (0.0, 0.32, -0.52), (0.64, 0.035, 0.012), 8)
    cube("Dz_cut_edge", (0.0, -0.31, -0.39), (0.7, 0.03, 0.05), "steel_light", blade)
    for i in range(7):
        x = -0.54 + 0.18 * i
        cone(f"Dz_tooth_{i}", (x, -0.32, -0.42), (x, -0.34, -0.56), 0.04, "steel_light", blade, 6)
    for side in (-1.0, 1.0):
        cube(f"Dz_plate_wing_{side:+.0f}", (0.69 * side, 0.03, -0.42), (0.03, 0.34, 0.12), "rust_dark", blade, (0.0, 15.0 * side, 0.0))
    for x in (-0.45, -0.15, 0.15, 0.45):
        for y in (-0.2, 0.15):
            blob(f"Dz_rivet_{x:+.2f}_{y:+.2f}", (x, y, -0.4 - 0.12 * ((y + 0.33) / 0.71) ** 2 - 0.035), (0.02, 0.02, 0.02), "steel_light", blade, 6, 4)

    if preview_ball:
        ball = blob("PreviewBall", (0.0, 0.6, -1.65), (0.6, 0.6, 0.6), "sand", root, 20, 14)
        ball.name = "PreviewBall"



# ------------------------------------------------------------------ SALETÉ

def grime(root_name: str, seed: int, n_rays: int = 160) -> None:
    """Salit une machine : on lance des rayons vers elle et on colle de fines
    taches irrégulières là où ils touchent, parentées à la pièce touchée (elles
    suivent les pivots). Sable collé en bas, rouille sur l'acier, crasse sur
    la tôle, coulures d'huile qui descendent sur les flancs."""
    import random
    from mathutils import Matrix
    rnd = random.Random(seed)
    root = bpy.data.objects[root_name]
    parts = [o for o in root.children_recursive if o.type == "MESH" and not o.name.startswith("Preview")]
    bpy.context.view_layer.update()
    pts = [o.matrix_world @ Vector(c) for o in parts for c in o.bound_box]
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    center, size = (lo + hi) / 2, (hi - lo).length
    ground = root.matrix_world.translation.z
    depsgraph = bpy.context.evaluated_depsgraph_get()
    allowed = set(parts)

    hits = []
    for _ in range(n_rays):
        d = Vector((rnd.gauss(0, 1), rnd.gauss(0, 1), rnd.gauss(0, 1) * 0.7)).normalized()
        origin = center + d * size
        target = Vector((rnd.uniform(lo.x, hi.x), rnd.uniform(lo.y, hi.y), rnd.uniform(lo.z, hi.z)))
        ok, loc, nrm, _i, obj, _m = bpy.context.scene.ray_cast(depsgraph, origin, (target - origin).normalized())
        if ok and obj in allowed:
            hits.append((loc.copy(), nrm.normalized(), obj))

    scene = bpy.context.scene

    def project(v: Vector, n: Vector):
        """Plaque un point sur la surface (rayon le long de -n)."""
        ok, hit, hn, _i, o, _m = scene.ray_cast(depsgraph, v + n * 0.06, -n, distance=0.14)
        if ok and o in allowed:
            return hit, hn.normalized()
        return None

    patches = []
    for k, (loc, nrm, obj) in enumerate(hits):
        mat = obj.active_material.name if obj.active_material else ""
        if mat in ("eye", "steel_light"):
            continue
        h = loc.z - ground
        streak = False
        if h < 0.32 and rnd.random() < 0.85:
            kind, r = "dust", rnd.uniform(0.05, 0.11)
        elif mat.startswith("steel") or mat == "tread":
            kind, r = rnd.choice(["rust", "rust", "rust_dark", "grime"]), rnd.uniform(0.025, 0.07)
        elif mat in ("rust", "rust_dark", "hazard", "wood", "wood_dark"):
            kind, r = rnd.choice(["grime", "grime", "rust_dark", "dust"]), rnd.uniform(0.03, 0.08)
        else:
            continue
        z = nrm
        if abs(nrm.z) < 0.55 and rnd.random() < 0.35:
            streak = True
            kind = rnd.choice(["oil", "grime", "rust"])
        if streak:
            down = Vector((0, 0, -1))
            y = (down - z * down.dot(z)).normalized()
            sx, sy = r * 0.35, r * 2.2
            c0 = loc + y * sy * 0.8
        else:
            y = z.orthogonal().normalized()
            y.rotate(Matrix.Rotation(rnd.uniform(0, math.tau), 3, z))
            sx, sy = r, r * rnd.uniform(0.6, 1.0)
            c0 = loc
        x = y.cross(z)
        # Contour irrégulier : centre + anneau intérieur + anneau extérieur,
        # chaque point plaqué sur la surface (suit les courbes)
        m = 10
        jit = [rnd.uniform(0.6, 1.0) for _ in range(m)]
        centre = project(c0, z) or (loc, z)
        rings = []
        for f in (0.5, 1.0):
            ring = []
            for i in range(m):
                a = 2 * math.pi * i / m
                q = c0 + x * (math.cos(a) * sx * jit[i] * f) + y * (math.sin(a) * sy * jit[i] * f)
                pr = project(q, z)
                if pr is None:
                    pr = ring[-1] if ring else centre
                ring.append(pr)
            rings.append(ring)
        patches.append((k, kind, obj, centre, rings))

    for k, kind, obj, centre, rings in patches:
        inv = obj.matrix_world.inverted()
        bm = bmesh.new()

        def vert(pn, off):
            return bm.verts.new(inv @ (pn[0] + pn[1] * off))

        ct = vert(centre, 0.005)
        inner = [vert(pn, 0.005) for pn in rings[0]]
        outer = [vert(pn, 0.005) for pn in rings[1]]
        under = [vert(pn, -0.004) for pn in rings[1]]
        m = len(inner)
        for i in range(m):
            j = (i + 1) % m
            bm.faces.new((ct, inner[i], inner[j]))
            bm.faces.new((inner[i], outer[i], outer[j], inner[j]))
            bm.faces.new((outer[i], under[i], under[j], outer[j]))
        bm.faces.new(list(reversed(under)))
        old = toonkit.SMOOTH
        toonkit.SMOOTH = False
        try:
            patch = finish(f"{root_name}_grime_{k}", bm, [kind], obj)
        except ValueError:
            continue
        finally:
            toonkit.SMOOTH = old
        patch.matrix_parent_inverse = Matrix.Identity(4)


def consolidate() -> None:
    """Export : fusionne tous les meshes sous chaque pivot (empty) en un seul
    objet multi-matériaux, pour limiter le nombre de nœuds et d'appels de
    dessin dans Godot. Les pivots restent, avec leur nom."""
    groups: dict = {}
    for o in list(bpy.data.objects):
        if o.type != "MESH":
            continue
        piv = o.parent
        while piv is not None and piv.type != "EMPTY":
            piv = piv.parent
        groups.setdefault(piv.name if piv else "", []).append(o)
    for piv_name, objs in groups.items():
        piv = bpy.data.objects.get(piv_name)
        for o in objs:
            mw = o.matrix_world.copy()
            o.parent = piv
            o.matrix_world = mw
        bpy.ops.object.select_all(action="DESELECT")
        for o in objs:
            o.select_set(True)
        bpy.context.view_layer.objects.active = objs[0]
        bpy.ops.object.join()
        joined = bpy.context.view_layer.objects.active
        joined.name = f"{piv_name}_mesh"
        joined.data.name = joined.name


# ------------------------------------------------------------------ APERÇU

def setup_preview_render(path: str, cam_loc, target, res=(1800, 800), ortho=None) -> None:
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_WORKBENCH"
    shading = scene.display.shading
    shading.light = "STUDIO"
    shading.color_type = "MATERIAL"
    shading.show_object_outline = True
    shading.object_outline_color = (0.05, 0.03, 0.02)
    shading.show_cavity = True
    shading.cavity_type = "BOTH"
    shading.show_shadows = True
    shading.shadow_intensity = 0.4
    scene.display.light_direction = (0.4, -0.5, 0.75)
    scene.render.resolution_x, scene.render.resolution_y = res
    scene.render.film_transparent = False
    world = scene.world or bpy.data.worlds.new("World")
    scene.world = world
    world.color = (0.86, 0.78, 0.62)
    shading.background_type = "WORLD"

    cam = bpy.data.objects.get("PreviewCam")
    if cam is None:
        cam = bpy.data.objects.new("PreviewCam", bpy.data.cameras.new("PreviewCam"))
        bpy.context.collection.objects.link(cam)
    cam.location = cam_loc
    direction = Vector(target) - Vector(cam_loc)
    cam.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
    if ortho:
        cam.data.type = "ORTHO"
        cam.data.ortho_scale = ortho
    else:
        cam.data.type = "PERSP"
        cam.data.lens = 50
    scene.camera = cam
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)


## Pose de frappe : rotation.x des pivots Arm, Forearm et Pick, en degrés
STRIKE_ARM_DEG = -60.0
STRIKE_FOREARM_DEG = -60.0
STRIKE_PICK_DEG = 200.0
## Repos : poignet tourné pour que la pointe vise vers l'avant
REST_PICK_DEG = 100.0


def build() -> None:
    export = "--export" in sys.argv
    reset_scene()
    build_digger(Vector((-3.0, 0, 0)))
    build_drone(Vector((0.0, 0, 0)))
    build_dozer(Vector((3.2, 0, 0)), preview_ball=not export)
    for i, name in enumerate(("Digger", "Drone", "Dozer")):
        grime(name, 7 + i)

    if not export:
        # Sol de sable pour l'aperçu
        bpy.ops.mesh.primitive_plane_add(size=30.0, location=(0, 0, 0))
        ground = bpy.context.active_object
        ground.name = "PreviewGround"
        ground.data.materials.append(material("sand"))
        out = os.path.join(ROOT, "art_src")
        setup_preview_render(os.path.join(out, "machines_back.png"), (5.2, -9.5, 4.2), (0.2, 0.6, 0.7))
        setup_preview_render(os.path.join(out, "machines_front.png"), (-6.0, 9.0, 4.0), (0.2, -0.4, 0.7))
        # Profil du digger : repos puis frappe (queue basculée vers l'avant)
        for o in bpy.data.objects:
            top = o
            while top.parent:
                top = top.parent
            if top.name in ("Drone", "Dozer"):
                o.hide_render = True
        bpy.data.objects["Pick"].rotation_euler.x = math.radians(REST_PICK_DEG)
        arm = bpy.data.objects["Arm"]
        setup_preview_render(os.path.join(out, "digger_rest.png"), (-9.0, 0.6, 1.3), (-3.0, 0.6, 1.3), (1000, 900), ortho=4.4)
        fore = bpy.data.objects["Forearm"]
        arm.rotation_euler.x = math.radians(STRIKE_ARM_DEG)
        fore.rotation_euler.x = math.radians(STRIKE_FOREARM_DEG)
        pk = bpy.data.objects["Pick"]
        pk.rotation_euler.x = math.radians(STRIKE_PICK_DEG)
        setup_preview_render(os.path.join(out, "digger_strike.png"), (-9.0, 0.6, 1.3), (-3.0, 0.6, 1.3), (1000, 900), ortho=4.4)
        arm.rotation_euler.x = 0.0
        fore.rotation_euler.x = 0.0
        pk.rotation_euler.x = 0.0
        for o in bpy.data.objects:
            o.hide_render = False
        for name in ("PreviewGround", "PreviewCam"):
            obj = bpy.data.objects.get(name)
            if obj:
                bpy.data.objects.remove(obj)
        bpy.ops.wm.save_as_mainfile(filepath=os.path.join(ROOT, "art_src/blender/machines.blend"))
        print("Aperçus rendus")
        return
    consolidate()
    save_and_export("art_src/blender/machines.blend", "Asset/Model/Enemy/machines.glb")


build()
