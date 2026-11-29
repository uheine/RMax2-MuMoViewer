"""Erzeugt den Soundtrack per Code: ruhiger House-Groove mit E-Piano, Pluck und Whooshes."""
import wave

import numpy as np

SR = 44100
BPM = 100
# Szenenwechsel im Video, dort setzt ein Whoosh ein
WHOOSHES = [0.0, 2.55, 7.05, 11.95, 15.4, 20.1, 23.25]


def _note(midi):
    return 440.0 * 2 ** ((midi - 69) / 12)


def _add(buf, start, sig):
    n = buf.shape[-1]
    i = int(start * SR)
    j = min(n, i + sig.shape[-1])
    if 0 <= i < n:
        buf[:, i:j] += sig[..., : j - i]


def _epiano(f, length):
    """Weiches FM-E-Piano."""
    t = np.arange(int(length * SR)) / SR
    mod = np.sin(2 * np.pi * f * 2 * t) * 1.2 * np.exp(-t * 3)
    sig = np.sin(2 * np.pi * f * t + mod) * np.exp(-t * 1.4)
    att = min(len(t), int(0.01 * SR))
    sig[:att] *= np.linspace(0, 1, att)
    return sig


def _pan(sig, p):
    return np.vstack([sig * (1 - p) ** 0.5, sig * (1 + p) ** 0.5]) / 2 ** 0.5


def render(path, seconds):
    n = int(seconds * SR)
    mix = np.zeros((2, n))
    beat = 60 / BPM
    rng = np.random.default_rng(3)
    # D-Dur: D - Bm - G - A, je ein Takt
    chords = [[62, 66, 69, 73], [59, 62, 66, 69], [55, 59, 62, 66], [57, 61, 64, 68]]
    bass = [38, 35, 31, 33]
    groove_start = 2.55
    bars = int(seconds / (4 * beat)) + 1

    for bar in range(bars):
        t0 = bar * 4 * beat
        ch = chords[bar % 4]
        for hit in (0, 1.5, 2.5):                         # E-Piano, synkopiert
            for k, m in enumerate(ch):
                _add(mix, t0 + hit * beat + k * 0.012,
                     _pan(0.05 * _epiano(_note(m), 1.6), -0.3 + 0.2 * k))
        if t0 + 4 * beat < groove_start:
            continue
        for i in range(8):                               # Bass in Achteln, Oktavsprung
            tb = t0 + i * beat / 2
            if tb < groove_start:
                continue
            m = bass[bar % 4] + (12 if i % 2 else 0)
            ln = int(beat / 2 * SR)
            tt = np.arange(ln) / SR
            sig = np.sin(2 * np.pi * _note(m) * tt) + 0.3 * np.sin(4 * np.pi * _note(m) * tt)
            sig *= np.exp(-tt * 6) * np.minimum(1, tt * 400)
            _add(mix, tb, _pan(0.16 * sig, 0))
        for i in range(4):
            tb = t0 + i * beat
            if tb < groove_start:
                continue
            lk = int(0.3 * SR)                           # Kick
            tk = np.arange(lk) / SR
            freq = 46 + 90 * np.exp(-tk * 35)
            kick = np.sin(2 * np.pi * np.cumsum(freq) / SR) * np.exp(-tk * 11)
            _add(mix, tb, _pan(0.5 * kick, 0))
            if i in (1, 3):                              # Clap
                lc = int(0.18 * SR)
                cl = rng.standard_normal(lc)
                cl = np.diff(cl, prepend=0) * np.exp(-np.arange(lc) / SR * 22)
                _add(mix, tb, _pan(0.07 * cl, 0.1))
            for s in range(4):                           # Shaker in Sechzehnteln
                ls = int(0.04 * SR)
                sh = np.diff(rng.standard_normal(ls), prepend=0) * np.exp(-np.arange(ls) / SR * 90)
                _add(mix, tb + s * beat / 4, _pan((0.035 if s % 2 else 0.018) * sh, 0.4))

    # Pluck-Melodie ab dem zweiten Monitor
    step = beat / 2
    t, i = 7.05, 0
    pattern = [0, 2, 1, 3, 2, 1, 0, 2]
    while t < seconds - 1.2:
        bar = int(t / (4 * beat))
        m = chords[bar % 4][pattern[i % 8]] + 12
        ln = int(0.4 * SR)
        tt = np.arange(ln) / SR
        sig = (np.sin(2 * np.pi * _note(m) * tt) + 0.4 * np.sin(6 * np.pi * _note(m) * tt)) * np.exp(-tt * 9)
        _add(mix, t, _pan(0.045 * sig, 0.5 if i % 2 else -0.5))
        t += step
        i += 1

    for w in WHOOSHES:                                   # Rauschen mit wanderndem Filter
        ln = int(0.7 * SR)
        noise = rng.standard_normal(ln)
        k = np.linspace(40, 4, ln).astype(int)
        cs = np.cumsum(np.concatenate([[0], noise]))
        idx = np.arange(ln)
        lo = np.clip(idx - k, 0, ln)
        sm = (cs[idx + 1] - cs[lo]) / (idx + 1 - lo)
        env = np.sin(np.linspace(0, np.pi, ln)) ** 2
        _add(mix, max(0, w - 0.35), _pan(0.22 * sm * env, 0))

    fade = int(1.4 * SR)
    mix[:, -fade:] *= np.linspace(1, 0, fade)
    mix = np.tanh(mix * 1.3) / np.tanh(1.3)
    mix *= 0.85 / max(1e-6, np.abs(mix).max())
    pcm = (mix.T * 32767).astype(np.int16)
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(2)
        wf.setsampwidth(2)
        wf.setframerate(SR)
        wf.writeframes(pcm.tobytes())
