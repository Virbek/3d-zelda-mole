# Sons de synthèse des trois machines ennemies (digger, drone, dozer).
# Provisoires mais jouables : à remplacer par des sons ElevenLabs du même nom
# (prompts dans audio/PROMPTS_ELEVENLABS.md, section 3) quand tu veux.
#
#   python3 audio/gen_machine_sfx.py
#
# Écrit dans audio/sfx/ (mono, 44,1 kHz, 16 bits). Le nom du fichier est la
# clé du son : drone_throw.wav -> Sfx.play("drone_throw", ...).
# Rendu sec : la réverbération vient du bus audio de Godot.

import math
import os
import random
import wave

import numpy as np

SR = 44100
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "sfx")
rng = np.random.default_rng(7)
random.seed(7)


# ------------------------------------------------------------------ OUTILS

def t_axis(dur: float) -> np.ndarray:
    return np.arange(int(dur * SR)) / SR


def noise(dur: float) -> np.ndarray:
    return rng.uniform(-1.0, 1.0, int(dur * SR))


def onepole_lp(x: np.ndarray, cutoff) -> np.ndarray:
    """Passe-bas un pôle ; cutoff peut varier dans le temps (tableau)."""
    c = np.broadcast_to(np.asarray(cutoff, dtype=float), x.shape)
    a = 1.0 - np.exp(-2.0 * np.pi * c / SR)
    y = np.empty_like(x)
    acc = 0.0
    for i in range(len(x)):
        acc += a[i] * (x[i] - acc)
        y[i] = acc
    return y


def lp(x, cutoff, order=2):
    for _ in range(order):
        x = onepole_lp(x, cutoff)
    return x


def bp(x, lo, hi, order=2):
    return lp(x, hi, order) - lp(x, lo, order)


def hp(x, cutoff, order=1):
    return x - lp(x, cutoff, order)


def env_exp(dur: float, decay: float, attack: float = 0.002) -> np.ndarray:
    t = t_axis(dur)
    a = np.clip(t / max(attack, 1e-4), 0.0, 1.0)
    return a * np.exp(-t / decay)


def pad(x: np.ndarray, dur: float, at: float = 0.0) -> np.ndarray:
    out = np.zeros(int(dur * SR))
    i = int(at * SR)
    n = min(len(x), len(out) - i)
    if n > 0:
        out[i:i + n] += x[:n]
    return out


def osc(freq, dur: float, shape: str = "sine") -> np.ndarray:
    """Oscillateur à fréquence variable (freq scalaire ou tableau)."""
    f = np.broadcast_to(np.asarray(freq, dtype=float), (int(dur * SR),))
    ph = np.cumsum(f) / SR
    if shape == "sine":
        return np.sin(2 * np.pi * ph)
    if shape == "saw":
        return 2.0 * (ph % 1.0) - 1.0
    if shape == "square":
        return np.sign(np.sin(2 * np.pi * ph))
    raise ValueError(shape)


def clang(dur: float, base: float, decay: float, partials=(1.0, 2.76, 5.40, 8.93, 13.3)) -> np.ndarray:
    """Tôle frappée : partiels inharmoniques qui s'éteignent vite (aigus d'abord)."""
    t = t_axis(dur)
    out = np.zeros_like(t)
    for k, p in enumerate(partials):
        out += np.sin(2 * np.pi * base * p * t + random.random() * 6.28) * np.exp(-t / (decay / (1 + k * 0.7))) / (1 + k * 0.5)
    return out * env_exp(dur, 10.0, 0.0008)


def thud(dur: float, f0: float, f1: float, decay: float) -> np.ndarray:
    """Coup sourd : sinus qui chute en fréquence + souffle grave."""
    t = t_axis(dur)
    f = f1 + (f0 - f1) * np.exp(-t / 0.03)
    body = osc(f, dur) * np.exp(-t / decay)
    click = lp(noise(dur), 900) * np.exp(-t / 0.012) * 1.5
    return body + click


def hiss(dur: float, lo: float, hi: float) -> np.ndarray:
    return bp(noise(dur), lo, hi)


def sparks(dur: float, density: float, at: float = 0.0) -> np.ndarray:
    """Crépitement électrique : impulsions aiguës au hasard."""
    out = np.zeros(int(dur * SR))
    n = int(density * dur)
    for _ in range(n):
        i = int(rng.uniform(at, dur) * SR)
        ln = int(rng.uniform(0.002, 0.012) * SR)
        burst = rng.uniform(-1.0, 1.0, ln) * np.exp(-np.arange(ln) / (ln * 0.3)) * rng.uniform(0.3, 1.0)
        out[i:i + ln] += burst[:len(out) - i]
    return hp(out, 2500, 2)


def loopify(x: np.ndarray, fade: float = 0.08) -> np.ndarray:
    """Boucle sans clic : la fin se fond dans le début."""
    n = int(fade * SR)
    head, body, tail = x[:n], x[n:-n] if n else x, x[-n:]
    w = np.linspace(0.0, 1.0, n)
    mixed = tail * (1.0 - w) + head * w
    return np.concatenate([body, mixed])


def finish(name: str, x: np.ndarray, peak_db: float = -3.0, fade_out: float = 0.01) -> None:
    x = x - np.mean(x)
    if fade_out > 0:
        n = int(fade_out * SR)
        x[-n:] *= np.linspace(1.0, 0.0, n)
    x = np.tanh(x / (np.max(np.abs(x)) + 1e-9) * 1.4) / np.tanh(1.4)   # léger écrêtage doux : plus « punchy »
    x *= 10 ** (peak_db / 20.0)
    data = (np.clip(x, -1, 1) * 32767).astype(np.int16)
    path = os.path.join(OUT, name + ".wav")
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(data.tobytes())
    print(f"{name}.wav  {len(x) / SR:.2f} s")


# ------------------------------------------------------------------ DIGGER

def digger_windup() -> None:
    """Queue qui s'arme : vérin hydraulique qui monte en pression, servo qui
    grimpe dans l'aigu, cliquetis de crémaillère."""
    d = 0.45
    t = t_axis(d)
    f = 140 + 260 * (t / d) ** 1.6
    whine = osc(f, d, "saw") * 0.5 + osc(f * 2.01, d, "saw") * 0.25
    whine = lp(whine, 1800) * np.clip(t / 0.05, 0, 1)
    press = hiss(d, 1500, 6000) * (0.15 + 0.5 * (t / d) ** 2)
    ratchet = np.zeros_like(t)
    for k, at in enumerate(np.cumsum(np.linspace(0.07, 0.03, 9))):
        if at < d - 0.02:
            ratchet += pad(clang(0.03, 1800 + 120 * k, 0.006), d, at) * 0.6
    finish("digger_windup", whine + press + ratchet, -8.0)


def digger_strike() -> None:
    """La pioche s'abat : sifflement d'air, gros impact au sol, tintement du
    fer, terre et sable projetés."""
    d = 0.6
    t = t_axis(d)
    swoosh = bp(noise(d), 400, 2500) * np.exp(-((t - 0.05) / 0.035) ** 2) * 0.7
    hit_at = 0.08
    impact = pad(thud(0.4, 160, 45, 0.12), d, hit_at) * 1.4
    ring = pad(clang(0.45, 610, 0.12), d, hit_at) * 0.55
    dirt = pad(lp(noise(0.4), 2500) * env_exp(0.4, 0.09, 0.004), d, hit_at + 0.005) * 0.6
    finish("digger_strike", swoosh + impact + ring + dirt, -2.5)


# ------------------------------------------------------------------ DRONE

def drone_rotor() -> None:
    """Boucle : pales qui hachent l'air (~32 Hz) sur un moteur électrique."""
    d = 1.5
    t = t_axis(d)
    # Boucle de d - fondu = 1,375 s : tout ce qui tourne y fait un nombre
    # entier de cycles (44 coups de pales, moteur à 312 Hz), sinon ça claque
    chop_hz = 32.0
    chop = 0.5 + 0.5 * np.cos(2 * np.pi * chop_hz * t)
    air = bp(noise(d), 250, 1800) * (0.35 + 0.65 * chop ** 3)
    motor = (osc(312, d, "saw") * 0.3 + osc(624, d) * 0.2 + osc(936, d) * 0.08)
    motor = lp(motor, 2200) * (1.0 + 0.08 * np.sin(2 * np.pi * (4 / 1.375) * t))
    x = loopify(air + motor * 0.6, 0.125)
    finish("drone_rotor", x, -6.0, fade_out=0.0)


def drone_throw() -> None:
    """Les pinces lâchent la caisse : déclic métallique, servo, et la caisse
    qui part en tournoyant dans l'air."""
    d = 0.42
    t = t_axis(d)
    clack = clang(0.08, 1450, 0.018) * 0.9 + pad(clang(0.06, 1900, 0.012), 0.08, 0.025) * 0.6
    servo = lp(osc(520 - 180 * np.clip(t / 0.12, 0, 1), d, "square"), 1600) * np.exp(-t / 0.05) * 0.25
    whoosh = bp(noise(d), 300, 1500 + 1500 * np.exp(-t / 0.15)) * np.exp(-((t - 0.16) / 0.09) ** 2)
    whoosh *= 0.75 + 0.25 * np.sin(2 * np.pi * 14 * t)     # caisse qui culbute
    finish("drone_throw", pad(clack, d) + servo + whoosh * 0.9, -3.0)


def crate_smash() -> None:
    """Caisse qui se fracasse : craquements de planches, choc sourd, éclats."""
    d = 0.5
    t = t_axis(d)
    body = thud(d, 220, 80, 0.07) * 0.9
    cracks = np.zeros_like(t)
    for k in range(7):
        at = rng.uniform(0.0, 0.08)
        ln = rng.uniform(0.02, 0.06)
        burst = bp(noise(ln), rng.uniform(500, 900), rng.uniform(2500, 4500)) * env_exp(ln, ln * 0.25, 0.001)
        cracks += pad(burst, d, at) * rng.uniform(0.6, 1.2)
    debris = np.zeros_like(t)
    for _ in range(14):
        at = rng.uniform(0.06, 0.4)
        debris += pad(bp(noise(0.02), 1200, 5000) * env_exp(0.02, 0.004), d, at) * rng.uniform(0.15, 0.5)
    finish("crate_smash", body + cracks * 1.3 + debris, -3.0)


# ------------------------------------------------------------------ DOZER

def dozer_engine() -> None:
    """Boucle : vieux diesel au ralenti, explosions régulières et ferraille
    qui vibre."""
    d = 1.6
    t = t_axis(d)
    rate = 15.0              # boucle de 1,4 s (après fondu) : 21 coups exacts
    x = np.zeros_like(t)
    for k in range(int(rate * d)):
        at = k / rate + rng.uniform(-0.004, 0.004)
        amp = 0.8 + 0.2 * (k % 2)
        x += pad(thud(0.09, 95, 50, 0.03) * amp, d, max(at, 0.0))
    rumble = lp(noise(d), 160) * 1.5
    rattle = bp(noise(d), 1800, 4500) * (0.5 + 0.5 * np.cos(2 * np.pi * rate * t)) ** 6 * 0.25
    finish("dozer_engine", loopify(x + rumble + rattle, 0.2), -8.0, fade_out=0.0)


def dozer_rev() -> None:
    """Annonce de la charge : le moteur s'emballe, la ferraille tremble."""
    d = 0.7
    t = t_axis(d)
    rate = 14 + 34 * (t / d) ** 1.3
    ph = np.cumsum(rate) / SR
    pulses = (0.5 + 0.5 * np.cos(2 * np.pi * ph)) ** 8
    body = lp(noise(d), 300) * pulses * 2.0 + osc(rate * 3.0, d, "saw") * 0.25
    body = lp(body, 700 + 1500 * t / d)
    exhaust = hiss(d, 600, 3000) * (t / d) ** 2 * 0.35
    finish("dozer_rev", body + exhaust, -7.0)


# ------------------------------------------------------------------ COMMUNS

def machine_stun() -> None:
    """Machine sonnée : étincelles, moteur qui hoquette, ressort qui vibre."""
    d = 0.9
    t = t_axis(d)
    gate = (np.sin(2 * np.pi * 9 * t) > -0.2).astype(float)
    sputter = lp(osc(180 + 40 * np.sin(2 * np.pi * 3 * t), d, "saw"), 1200) * lp(gate, 60, 1) * np.exp(-t / 0.6) * 0.5
    zap = sparks(d, 60) * 1.4
    boing = osc(420 * (1 + 0.15 * np.sin(2 * np.pi * 11 * t)), d) * np.exp(-t / 0.25) * 0.35
    finish("machine_stun", sputter + zap + boing, -4.0)


def machine_death() -> None:
    """Machine détruite : le moteur s'éteint en descendant, pièces qui
    tombent, gros choc, dernières étincelles."""
    d = 1.1
    t = t_axis(d)
    f = 260 * np.exp(-t / 0.35) + 40
    powerdown = lp(osc(f, d, "saw"), 1500) * np.exp(-t / 0.5) * 0.6
    crash = pad(thud(0.5, 140, 40, 0.15), d, 0.05) * 1.2
    parts = np.zeros_like(t)
    for k in range(5):
        at = 0.05 + rng.uniform(0.0, 0.5)
        parts += pad(clang(0.25, rng.uniform(500, 1400), rng.uniform(0.03, 0.08)), d, at) * rng.uniform(0.3, 0.6)
    zap = sparks(d, 25) * np.clip((t - 0.2) / 0.1, 0, 1)
    finish("machine_death", powerdown + crash + parts + zap * 0.9, -3.0, fade_out=0.08)


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    for fn in (digger_windup, digger_strike, drone_rotor, drone_throw, crate_smash,
               dozer_engine, dozer_rev, machine_stun, machine_death):
        fn()
