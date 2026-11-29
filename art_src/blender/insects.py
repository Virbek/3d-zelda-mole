# Refonte des trois insectes (concept, 3e jet : trapus mais plus méchants) :
# lucane-cisaille (mêlée), guêpe des sables (tireur), bousier des dunes (chargeur).
#
#   blender -b -P art_src/blender/insects.py
#
# Produit art_src/blender/insects.blend et Asset/Model/Enemy/insects.glb.
#
# Direction (retours de l'utilisateur, 2026-11-28) :
#   - formes trapues et rondes (2e jet « mignon ») MAIS sans gros yeux de
#     dessin animé (rejetés) : petits yeux d'insecte plissés sous une arcade,
#     pointes, griffes, dard et mandibules acérés — « un peu plus méchants » ;
#   - le tireur devient une GUÊPE DES SABLES : couleurs du désert (sable,
#     terre cuite, crème), collerette duveteuse, ailes poudrées, abdomen court.
# Langage commun : vivants (jamais de métal), carapaces bombées à nervures
# claires, yeux ambre (le cyan reste aux machines, l'orange au télégraphe).
#
# Origine au sol, avant en -Z (repère Godot). Pivots prévus pour l'intégration :
#   Stag : Pincer_L / Pincer_R, Leg_0..5
#   Wasp : Body, Abdomen, WingHinge_0..3
#   Dung : DungLeg_0..5 (DungLeg_0 / 1 = pattes avant-râteaux ; noms uniques
#          dans le .glb, sinon Blender renomme en Leg_0.001)
# Matériaux toon : <espèce>, <espèce>_dark, <espèce>_light, wing
# Matériau lumineux : eye (yeux en simple trait ambre, les gros yeux ronds ont été refusés)

import math
import os
import sys

sys.path.insert(0, os.path.dirname(__file__))
from toonkit import *  # noqa: E402,F401,F403
import toonkit  # noqa: E402
from mathutils import Vector  # noqa: E402

toonkit.PREVIEW.update({
    "stag": "#6a2e1c", "stag_dark": "#33160d", "stag_light": "#a35a34",
    "wasp": "#d4a565", "wasp_dark": "#7a4426", "wasp_light": "#f0dfb6",
    "dung": "#2f4428", "dung_dark": "#18231a", "dung_light": "#6b8c4f",
    "wing": "#f2e6c8", "eye": "#ffb84a",
})
toonkit.SMOOTH = True


def rounded(name, center, half, mat, parent, power=0.5, segs=14, rings=10):
    return blob(name, center, half, mat, parent, segs, rings, boxy(half, power))


def eye_slit(name, parent, center, length, side, tilt=20.0):
    """Œil en trait : fente fine et lumineuse, inclinée vers le centre (regard
    dur). Matériau « eye » : le jeu peut la faire virer à l'orange au télégraphe."""
    e = blob(f"{name}_slit", (0.0, 0.0, 0.0), (length, length * 0.16, length * 0.3), "eye", parent, 10, 6)
    e.location = g(*center)
    e.rotation_euler = (0.0, math.radians(-25.0 * side), math.radians(-tilt * side))


def stubby_leg(name, parent, hip, side, knee, foot, r, mat, foot_mat):
    """Patte courte et ronde sous un pivot de hanche (repère local du pivot)."""
    pivot = empty(name, g(*hip), parent)
    k = (knee[0] * side, knee[1], knee[2])
    f = (foot[0] * side, foot[1], foot[2])
    limb(f"{name}_femur", (0.0, 0.0, 0.0), k, r, mat, pivot, 8)
    blob(f"{name}_knee", k, (r * 1.2, r * 1.2, r * 1.2), mat, pivot, 8, 6)
    limb(f"{name}_tibia", k, f, r * 0.85, mat, pivot, 8)
    cone(f"{name}_claw", f, (f[0] + 0.05 * side, f[1] - 0.03, f[2] - 0.05), r * 0.75, foot_mat, pivot, 6)
    m = ((k[0] + f[0]) / 2, (k[1] + f[1]) / 2, (k[2] + f[2]) / 2)
    cone(f"{name}_spike", m, (m[0] + 0.06 * side, m[1] + 0.03, m[2]), r * 0.5, foot_mat, pivot, 5)
    return pivot


def ridge(name, parent, center, radii, mat, a_deg, n=7, r=0.016):
    """Nervure claire posée sur un volume ellipsoïde, d'avant en arrière."""
    cx, cy, cz = center
    rx, ry, rz = radii
    a = math.radians(a_deg)
    pts = []
    for i in range(n):
        t = -0.8 + 1.6 * i / (n - 1)
        s = math.sqrt(max(0.0, 1.0 - t * t))
        pts.append((cx + math.sin(a) * rx * s * 1.01, cy + math.cos(a) * ry * s * 1.01, cz + t * rz))
    for i in range(n - 1):
        limb(f"{name}_{i}", pts[i], pts[i + 1], r, mat, parent, 5)


# ------------------------------------------------------------------ LUCANE

def build_stag(at: Vector) -> None:
    root = empty("Stag", at)
    c, d, l = "stag", "stag_dark", "stag_light"

    # Dos rond et trapu, deux élytres avec une nervure chacune
    for side in (-1.0, 1.0):
        blob(f"S_elytron_{side:+.0f}", (0.19 * side, 0.6, 0.25), (0.28, 0.3, 0.42), c, root, 16, 10)
        ridge(f"S_ridge_{side:+.0f}", root, (0.19 * side, 0.6, 0.25), (0.28, 0.3, 0.42), l, 30.0 * side)
    limb("S_seam", (0.0, 0.88, -0.05), (0.0, 0.78, 0.55), 0.018, d, root, 6)
    blob("S_pronotum", (0.0, 0.62, -0.25), (0.36, 0.22, 0.2), c, root, 16, 10)
    for side in (-1.0, 1.0):
        cone(f"S_pron_spike_{side:+.0f}", (0.3 * side, 0.66, -0.25), (0.46 * side, 0.72, -0.3), 0.06, d, root, 6)
    # Grosse tête ronde, grands yeux tournés vers l'avant
    blob("S_head", (0.0, 0.62, -0.52), (0.3, 0.24, 0.22), d, root, 16, 10)
    for side in (-1.0, 1.0):
        eye_slit(f"S_eye_{side:+.0f}", root, (0.15 * side, 0.7, -0.7), 0.075, side)
    for side in (-1.0, 1.0):
        limb(f"S_ant_{side:+.0f}", (0.12 * side, 0.82, -0.6), (0.22 * side, 0.98, -0.66), 0.014, d, root, 5)
        blob(f"S_ant_ball_{side:+.0f}", (0.23 * side, 1.0, -0.66), (0.04, 0.04, 0.04), l, root, 8, 6)

    # Mandibles en pinces arrondies : un arc dodu, bout en boule, une bosse
    for side in (-1.0, 1.0):
        s = "L" if side < 0 else "R"
        piv = empty(f"Pincer_{s}", g(0.16 * side, 0.56, -0.66), root)
        arc = [(0.0, 0.0, 0.0), (0.12 * side, 0.04, -0.18), (0.12 * side, 0.07, -0.36), (0.02 * side, 0.07, -0.48)]
        radii = [0.08, 0.07, 0.06]
        for i in range(3):
            limb(f"S_mand_{s}_{i}", arc[i], arc[i + 1], radii[i], d, piv, 10)
        cone(f"S_mand_tip_{s}", arc[-1], (-0.12 * side, 0.06, -0.54), 0.05, d, piv, 8)
        cone(f"S_mand_tooth_{s}", (0.08 * side, 0.06, -0.3), (-0.04 * side, 0.07, -0.33), 0.04, l, piv, 6)
        cone(f"S_mand_tooth2_{s}", (0.1 * side, 0.06, -0.16), (0.0, 0.06, -0.2), 0.03, l, piv, 6)

    # Six pattes courtes
    for i, z in enumerate((-0.25, 0.08, 0.4)):
        for j, side in enumerate((-1.0, 1.0)):
            stubby_leg(f"Leg_{i * 2 + j}", root, (0.3 * side, 0.4, z), side,
                       (0.18, 0.02, -0.03 + 0.03 * i), (0.28, -0.36, -0.06 + 0.08 * i), 0.05, d, l)


# ------------------------------------------------------------------ GUÊPE DES SABLES

def build_wasp(at: Vector) -> None:
    root = empty("Wasp", at)
    body = empty("Body", g(0.0, 1.0, 0.0), root)
    c, d, l = "wasp", "wasp_dark", "wasp_light"

    # Thorax rond avec une collerette de duvet crème
    blob("W_thorax", (0.0, 0.04, -0.04), (0.2, 0.19, 0.21), c, body, 16, 10)
    for i in range(12):
        a = 2.0 * math.pi * i / 12
        blob(f"W_fuzz_{i}", (math.sin(a) * 0.17, 0.08 + math.cos(a) * 0.15, -0.2), (0.06, 0.06, 0.05), l, body, 8, 6)
    # Très grosse tête ronde, gros yeux, joues claires
    blob("W_head", (0.0, 0.12, -0.38), (0.21, 0.19, 0.17), c, body, 16, 10)
    blob("W_face", (0.0, 0.07, -0.5), (0.14, 0.11, 0.065), d, body, 10, 8)
    for side in (-1.0, 1.0):
        eye_slit(f"W_eye_{side:+.0f}", body, (0.065 * side, 0.1, -0.565), 0.06, side)
    for side in (-1.0, 1.0):
        # Antennes recourbées à boule
        limb(f"W_ant_a_{side:+.0f}", (0.06 * side, 0.29, -0.44), (0.12 * side, 0.45, -0.5), 0.015, d, body, 5)
        limb(f"W_ant_b_{side:+.0f}", (0.12 * side, 0.45, -0.5), (0.2 * side, 0.48, -0.6), 0.014, d, body, 5)
        blob(f"W_ant_ball_{side:+.0f}", (0.21 * side, 0.48, -0.62), (0.035, 0.035, 0.035), d, body, 8, 6)
        cone(f"W_mand_{side:+.0f}", (0.06 * side, -0.02, -0.52), (0.0, -0.08, -0.6), 0.032, d, body, 6)

    # Abdomen court et dodu, rayures terre cuite, petit dard
    abdomen = empty("Abdomen", g(0.0, 0.0, 0.16), body)
    limb("W_petiole", (0.0, -0.01, 0.0), (0.0, -0.03, 0.08), 0.05, d, abdomen, 6)
    segs = [(0.17, 0.19, 0.1), (0.3, 0.2, 0.1), (0.43, 0.17, 0.09), (0.54, 0.12, 0.07)]
    for i, (z, r, h) in enumerate(segs):
        blob(f"W_seg_{i}", (0.0, -0.06 - 0.025 * i, z), (r, r * 0.92, h), c if i % 2 == 0 else d, abdomen, 14, 8)
    cone("W_stinger", (0.0, -0.15, 0.58), (0.0, -0.22, 0.84), 0.04, d, abdomen, 8)

    # Ailes arrondies, poudrées
    for idx, (z, length, width) in enumerate([(-0.06, 0.5, 0.2), (0.08, 0.36, 0.15)]):
        for j, side in enumerate((-1.0, 1.0)):
            hinge = empty(f"WingHinge_{idx * 2 + j}", g(0.11 * side, 0.2, z), body)
            import bmesh
            bm = bmesh.new()
            pts = []
            n = 18
            for k in range(n):
                t = 2.0 * math.pi * k / n
                x = (math.cos(t) * 0.5 + 0.5) * length
                y = math.sin(t) * width * (0.5 if math.sin(t) > 0 else 0.6)
                pts.append(bm.verts.new((x * side, y, 0.0)))
            bm.faces.new(pts if side > 0 else list(reversed(pts)))
            w = finish(f"W_wing_{idx}_{j}", bm, ["wing"], hinge)
            w.rotation_euler = (0.0, 0.0, math.radians(-16.0 * side))

    # Petites pattes pendantes
    for i, z in enumerate((-0.12, 0.0, 0.1)):
        for j, side in enumerate((-1.0, 1.0)):
            stubby_leg(f"W_leg_{i * 2 + j}", body, (0.1 * side, -0.1, z), side,
                       (0.08, -0.08, 0.0), (0.06, -0.24, 0.04), 0.025, d, d)


# ------------------------------------------------------------------ BOUSIER

def build_dung(at: Vector) -> None:
    root = empty("Dung", at)
    c, d, l = "dung", "dung_dark", "dung_light"

    # Gros dos rond en dôme, côtes claires
    for side in (-1.0, 1.0):
        blob(f"D_elytron_{side:+.0f}", (0.17 * side, 0.46, 0.18), (0.29, 0.36, 0.42), c, root, 16, 10)
        for k, a in enumerate((18.0, 48.0)):
            ridge(f"D_rib_{side:+.0f}_{k}", root, (0.17 * side, 0.46, 0.18), (0.29, 0.36, 0.42), l, a * side, 6)
    limb("D_seam", (0.0, 0.8, -0.05), (0.0, 0.66, 0.52), 0.018, d, root, 6)
    blob("D_pronotum", (0.0, 0.46, -0.28), (0.33, 0.25, 0.2), c, root, 16, 10)
    cone("D_horn", (0.0, 0.66, -0.36), (0.0, 0.84, -0.46), 0.065, d, root, 8)
    # Tête ronde, pelle à dents pointues
    blob("D_head", (0.0, 0.42, -0.52), (0.27, 0.19, 0.18), d, root, 14, 10)
    for side in (-1.0, 1.0):
        eye_slit(f"D_eye_{side:+.0f}", root, (0.13 * side, 0.5, -0.68), 0.065, side)
    rounded("D_shovel", (0.0, 0.3, -0.7), (0.3, 0.04, 0.12), d, root, 0.6)
    for i in range(5):
        x = -0.22 + 0.11 * i
        cone(f"D_tooth_{i}", (x, 0.3, -0.8), (x * 1.08, 0.28, -0.92), 0.035, l, root, 6)

    # Pattes avant-râteaux dodues
    for j, side in enumerate((-1.0, 1.0)):
        piv = empty(f"DungLeg_{j}", g(0.26 * side, 0.3, -0.38), root)
        limb(f"D_rake_arm_{j}", (0.0, 0.0, 0.0), (0.1 * side, -0.1, -0.22), 0.055, d, piv, 8)
        rounded(f"D_rake_{j}", (0.12 * side, -0.14, -0.3), (0.09, 0.035, 0.08), d, piv, 0.6)
        for k in range(3):
            x = (0.06 + 0.06 * k) * side
            cone(f"D_rake_tooth_{j}_{k}", (x, -0.15, -0.36), (x * 1.1, -0.18, -0.46), 0.022, l, piv, 5)
    # Pattes du milieu et arrière, courtes
    for i, z in enumerate((0.02, 0.34)):
        for j, side in enumerate((-1.0, 1.0)):
            stubby_leg(f"DungLeg_{2 + i * 2 + j}", root, (0.28 * side, 0.28, z), side,
                       (0.16, 0.0, 0.02 + 0.04 * i), (0.24, -0.25, 0.04 + 0.08 * i), 0.05, d, l)


def build() -> None:
    reset_scene()
    build_stag(Vector((-3.0, 0, 0)))
    build_wasp(Vector((0.0, 0, 0)))
    build_dung(Vector((3.0, 0, 0)))
    save_and_export("art_src/blender/insects.blend", "Asset/Model/Enemy/insects.glb")


build()
