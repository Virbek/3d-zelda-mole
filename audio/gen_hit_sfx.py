# Son d'impact « tun » des coups portés au ratel : une note courte et ronde,
# avec une petite attaque claquée. Le jeu la rejoue de plus en plus aigu à
# chaque coup d'un même combo (voir ShovelEnemy.COMBO_STEPS).
#
#   python3 audio/gen_hit_sfx.py
#
# Écrit audio/sfx/hit_tun.wav (mono, 44,1 kHz, 16 bits). Note de base : sol 3
# (196 Hz) ; le jeu monte la hauteur avec pitch_scale.

import os
import wave

import numpy as np

SR = 44100
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "sfx")
BASE_HZ = 196.0
rng = np.random.default_rng(3)


def tun(dur: float = 0.42) -> np.ndarray:
    t = np.arange(int(dur * SR)) / SR
    # Le « t » : la hauteur tombe d'une quinte en 18 ms, puis tient la note
    f = BASE_HZ * (1.0 + 0.5 * np.exp(-t / 0.006))
    phase = 2.0 * np.pi * np.cumsum(f) / SR
    env = np.exp(-t / 0.11) * np.minimum(1.0, t / 0.002)
    body = np.sin(phase) + 0.35 * np.sin(2.0 * phase) * np.exp(-t / 0.05) + 0.12 * np.sin(3.0 * phase) * np.exp(-t / 0.03)
    # Petit claquement de bois au tout début
    click = rng.uniform(-1.0, 1.0, len(t)) * np.exp(-t / 0.004)
    click = np.convolve(click, np.ones(6) / 6.0, mode="same")
    return body * env + 0.5 * click


def write(name: str, x: np.ndarray, peak_db: float = -3.0) -> None:
    x = x - np.mean(x)
    n = int(0.01 * SR)
    x[-n:] *= np.linspace(1.0, 0.0, n)
    x = np.tanh(x / (np.max(np.abs(x)) + 1e-9) * 1.3) / np.tanh(1.3)
    x *= 10 ** (peak_db / 20.0)
    data = (np.clip(x, -1, 1) * 32767).astype(np.int16)
    path = os.path.join(OUT, name + ".wav")
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(data.tobytes())
    print(f"{name}.wav  {len(x) / SR:.2f} s")


if __name__ == "__main__":
    write("hit_tun", tun())
