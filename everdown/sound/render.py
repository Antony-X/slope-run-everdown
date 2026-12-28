"""Renders every sound of the game into sound/wav (48 kHz, 16 bit). Run: python sound/render.py
Loops are built on a circle (wrap-around adding, circular FFT filters), so the end always joins the start exactly."""
import os, sys, wave
import numpy as np

SR = 48000
BEAT = SR * 60 // 125            # 125 beats a minute, whole samples
S16, BAR = BEAT // 4, BEAT * 4
BARS = 16
N = BARS * BAR
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "wav")
rng = np.random.default_rng(7)

# One chord per two bars. Bass note, pad voicing.
CHORDS = [(38, [53, 57, 60, 64]), (34, [53, 57, 60, 62]), (41, [55, 57, 60, 65]), (36, [52, 55, 60, 62]),
          (38, [53, 57, 60, 64]), (31, [50, 53, 58, 69]), (34, [53, 57, 60, 62]), (36, [53, 55, 60, 62])]
LAST = (36, [52, 55, 60, 64])    # bar 16 resolves
bar_chord = lambda b: LAST if b == 15 else CHORDS[b // 2]

hz = lambda m: 440.0 * 2 ** ((m - 69) / 12)
T = lambda n: np.arange(int(n)) / SR
secs = lambda s: int(s * SR)


def save(name, x, peak=None, rms=None):
    x = np.atleast_2d(x)
    if x.shape[0] == 1 and name in STEREO: x = np.vstack([x, x])
    if rms: x = x * (10 ** (rms / 20) / np.sqrt(np.mean(x ** 2)))
    if peak is not None: x = x * (10 ** (peak / 20) / np.max(np.abs(x)))
    if np.max(np.abs(x)) > 0.98: x = x * (0.98 / np.max(np.abs(x)))
    d = np.round(x.T * 32767).astype("<i2")
    with wave.open(os.path.join(OUT, name + ".wav"), "wb") as w:
        w.setnchannels(d.shape[1]); w.setsampwidth(2); w.setframerate(SR); w.writeframes(d.tobytes())
STEREO = set()


def filt(x, lo=0.0, hi=1e9, order=4):
    """Circular band filter, zero phase."""
    f = np.fft.rfftfreq(x.shape[-1], 1 / SR)
    h = 1 / np.sqrt(1 + (f / hi) ** (2 * order))
    if lo > 0: h = h / np.sqrt(1 + (lo / np.maximum(f, 1e-3)) ** (2 * order))
    return np.fft.irfft(np.fft.rfft(x) * h, x.shape[-1])


def noise(n, lo, hi, order=3):
    x = filt(rng.standard_normal(n), lo, hi, order)
    return x / np.max(np.abs(x))


def saw(f, n, phase=None):
    dt = f / SR
    p = ((rng.random() if phase is None else phase) + np.arange(n) * dt) % 1.0
    y = 2 * p - 1
    a = p < dt; q = p[a] / dt; y[a] -= q + q - q * q - 1
    a = p > 1 - dt; q = (p[a] - 1) / dt; y[a] -= q * q + q + q + 1
    return y


def env(n, a, d=None, r=0.01):
    """Attack in seconds, optional exponential decay, release at the end."""
    t = T(n)
    e = np.minimum(1, t / a) if a > 0 else np.ones(n)
    e = e * e * (3 - 2 * e)
    if d: e = e * np.exp(-np.maximum(0, t - a) / d)
    k = min(n, secs(r)); e[n - k:] *= 0.5 + 0.5 * np.cos(np.linspace(0, np.pi, k))
    return e


def put(buf, start, sig, g=1.0, pan=0.0):
    idx = (int(start) + np.arange(sig.shape[-1])) % buf.shape[1]
    s = sig if sig.ndim == 2 else np.vstack([sig * np.cos((pan + 1) * np.pi / 4), sig * np.sin((pan + 1) * np.pi / 4)]) * 1.2
    buf[:, idx] += g * s


def room(length, damp=5000, pre=0.012, seed=3):
    r = np.random.default_rng(seed); n = secs(length * 1.3)
    x = r.standard_normal((2, n)) * np.exp(-T(n) * 6.9 / length) * np.minimum(1, T(n) / 0.02)
    x = np.pad(x, ((0, 0), (secs(pre), 0)))
    x = filt(np.pad(x, ((0, 0), (0, 4096))), 180, damp, 1)
    return x / np.sqrt(np.sum(x ** 2, axis=1, keepdims=True))


def wet(x, ir, amount, loop=True):
    if x.ndim == 1: x = np.vstack([x, x])
    n = x.shape[1] if loop else x.shape[1] + ir.shape[1]
    y = np.fft.irfft(np.fft.rfft(x, n) * np.fft.rfft(ir, n), n)
    return np.pad(x, ((0, 0), (0, n - x.shape[1]))) + amount * y


def echo(x, step, fb=0.45, n=5, hi=4000):
    y = x.copy(); w = filt(x, 300, hi, 1)
    for i in range(1, n + 1):
        w = w[::-1]                                   # ping pong
        y += np.roll(w, step * i, axis=1) * fb ** i
    return y


def pluck(f, n, bright=1.0, d=0.35, harm=14):
    t = T(n); y = np.zeros(n)
    for h in range(1, harm + 1):
        if f * h > 16000: break
        y += np.sin(2 * np.pi * f * h * t + h) / h ** (1.3 / bright) * np.exp(-t * (1 / d + h * 2.6 / bright))
    return y * env(n, 0.002)


def pump(depth, rec=0.3):
    p = (np.arange(N) % BEAT) / BEAT
    g = 1 - depth * np.exp(-p / rec * 1.6)
    k = 300; g[(np.arange(N) % BEAT) >= BEAT - k] *= np.tile(np.linspace(1, (1 - depth), k), N // BEAT)
    return g


# ---------------------------------------------------------------- music stems
def make_kick():
    n = secs(0.34); t = T(n)
    ph = 2 * np.pi * np.cumsum(47 + 125 * np.exp(-t / 0.028) + 500 * np.exp(-t / 0.004)) / SR
    return np.tanh(1.7 * np.sin(ph) * env(n, 0.001, 0.13, 0.05)) + 0.12 * noise(n, 2500, 9000) * np.exp(-t / 0.004)


def make_clap():
    n = secs(0.3); t = T(n); e = np.zeros(n)
    for d in (0, 0.011, 0.021): e += (t >= d) * np.exp(-np.maximum(0, t - d) / 0.007) * 0.6
    e += (t >= 0.03) * np.exp(-np.maximum(0, t - 0.03) / 0.07)
    return noise(n, 900, 7000, 2) * e * env(n, 0.0005)


def hat(d, lo=7000):
    n = secs(d * 5); return noise(n, lo, 15000, 3) * env(n, 0.0008, d)


def stems():
    hall, plate = room(3.2, 5000), room(1.4, 7000, seed=5)
    s = {}
    # Pad: wide soft saws, breathing with the beat.
    b = np.zeros((2, N))
    for i in range(8):
        for half in range(2):
            _, notes = bar_chord(i * 2 + half)
            if i < 7 and half: continue
            n = BAR * (1 if i == 7 else 2) + secs(0.5)
            e = env(n, 0.35, None, 0.6)
            for m in notes + [notes[0] - 12]:
                for v in range(6):
                    put(b, (i * 2 + half) * BAR, saw(hz(m) * 2 ** ((v - 2.5) * 0.055 / 12 * 1.3), n) * e, 0.1, (v % 2 * 2 - 1) * 0.8)
    dark, light = filt(b, 110, 700, 1), filt(b, 110, 2600, 1)
    lfo = 0.5 - 0.5 * np.cos(2 * np.pi * np.arange(N) / (N / 2))
    b = wet(dark * (1 - lfo) + light * lfo * 0.8 + 0.25 * light, hall, 0.55)
    s["pad"] = b * pump(0.45)
    # Sub bass: round, off the beat so the kick has the floor.
    b = np.zeros((2, N))
    for bar in range(BARS):
        m = bar_chord(bar)[0]
        for st in range(16):
            if st % 4 == 0: continue
            mm = m + (12 if st in (7, 14) else 0)
            n = int(S16 * 0.96); t = T(n); f = hz(mm)
            y = np.tanh(1.4 * (np.sin(2 * np.pi * f * t) + 0.35 * np.sin(4 * np.pi * f * t) + 0.12 * np.sin(6 * np.pi * f * t)))
            put(b, bar * BAR + st * S16, y * env(n, 0.005, None, 0.012), 0.8 if st % 4 == 2 else 0.5)
        n = BAR; put(b, bar * BAR, np.sin(2 * np.pi * hz(m) * T(n)) * env(n, 0.01, None, 0.02), 0.45)
    s["bass"] = filt(b, 28, 900, 2) * pump(0.7)
    # Drums: four on the floor, clap, open hat between.
    b = np.zeros((2, N)); c = np.zeros((2, N)); kick, clap, oh, ch = make_kick(), make_clap(), hat(0.06), hat(0.018, 8000)
    for bt in range(BARS * 4):
        put(b, bt * BEAT, kick, 1.0)
        put(b, bt * BEAT + BEAT // 2, oh, 0.24, 0.15)
        if bt % 2: put(c, bt * BEAT, clap, 0.6)
        for q in (1, 3): put(b, bt * BEAT + q * S16, ch, 0.13, -0.3)
    for bar in (7, 15):
        for q in range(8): put(c, bar * BAR + 2 * BEAT + q * S16, clap[:secs(0.12)] * env(secs(0.12), 0.0005), 0.14 + 0.05 * q, (q % 3 - 1) * 0.4)
    s["drums"] = b + wet(c, plate, 0.35)
    # Arpeggio: running sixteenths through the chord.
    b = np.zeros((2, N)); pat = [0, 2, 4, 1, 3, 5, 2, 4, 6, 4, 2, 5, 3, 7, 4, 2]
    for bar in range(BARS):
        c0 = sorted(bar_chord(bar)[1]); lad = [x + 12 for x in c0] + [x + 24 for x in c0]
        for st in range(16):
            acc = 1.0 if st % 8 in (0, 3, 6) else 0.6
            swell = 0.75 + 0.35 * np.sin(2 * np.pi * (bar + st / 16) / 8)
            put(b, bar * BAR + st * S16, pluck(hz(lad[pat[st]]), secs(0.45), 0.7 + 0.5 * acc * swell, 0.2), 0.4 * acc, 0.5 * (-1) ** st)
    s["arp"] = wet(echo(filt(b, 200, 9000, 1), S16 * 3, 0.42, 5), hall, 0.25) * pump(0.3)
    # Lead: a singing line over the top.
    mel = [[(0, 1.5, 69), (1.5, 1.5, 72), (3, 1, 74)], [(0, 3, 76), (3, 1, 74)], [(0, 1.5, 74), (1.5, 1.5, 72), (3, 1, 69)], [(0, 3.5, 65)],
           [(0, 1.5, 69), (1.5, 1.5, 72), (3, 1, 74)], [(0, 3, 77), (3, 1, 79)], [(0, 1.5, 79), (1.5, 1.5, 76), (3, 1, 74)], [(0, 3.5, 72)],
           [(0, 1.5, 81), (1.5, 1.5, 79), (3, 1, 77)], [(0, 2, 76), (2, 2, 77)], [(0, 1.5, 79), (1.5, 1.5, 77), (3, 1, 74)], [(0, 3, 70), (3, 1, 72)],
           [(0, 1.5, 74), (1.5, 1.5, 77), (3, 1, 79)], [(0, 3, 81), (3, 1, 84)], [(0, 1.5, 79), (1.5, 1.5, 77), (3, 1, 74)], [(0, 2, 76), (2, 2, 72)]]
    b = np.zeros((2, N))
    for bar, notes in enumerate(mel):
        for st, ln, m in notes:
            n = int(ln * BEAT) + secs(0.12); t = T(n); f = hz(m)
            vib = 0.004 * np.minimum(1, t / 0.5) * np.sin(2 * np.pi * 5.2 * t) / 5.2 * f
            y = sum(np.sin(2 * np.pi * h * (f * t + vib) + h) / h ** 1.25 * np.exp(-t * (h - 1) * 0.9) for h in range(1, 13))
            y2 = sum(np.sin(2 * np.pi * h * (f * 1.004 * t + vib) + 2 * h) / h ** 1.25 * np.exp(-t * (h - 1) * 0.9) for h in range(1, 13))
            e = env(n, 0.012, None, 0.14) * (0.65 + 0.35 * np.exp(-t / 0.25))
            put(b, bar * BAR + st * BEAT, y * e, 0.3, -0.35); put(b, bar * BAR + st * BEAT, y2 * e, 0.3, 0.35)
    s["lead"] = wet(echo(filt(b, 250, 8000, 1), S16 * 3, 0.38, 4), hall, 0.4) * pump(0.2)
    # Drive: gated chord stabs, growling octave bass and fast tops for the hottest runs.
    b = np.zeros((2, N)); c = np.zeros((2, N)); sh = hat(0.026, 9000); ride = hat(0.11, 5500)
    for bar in range(BARS):
        root, notes = bar_chord(bar)
        for st in (0, 3, 6, 10, 13):
            n = secs(0.17); e = env(n, 0.003, 0.09, 0.03)
            for m in notes:
                for v in range(4): put(b, bar * BAR + st * S16, saw(hz(m + 12) * 2 ** ((v - 1.5) * 0.1 / 12), n) * e, 0.12, (v % 2 * 2 - 1) * 0.7)
        for st in range(16):
            n = int(S16 * 0.85); y = saw(hz(root + (12 if st % 2 else 0)), n, 0.0) + saw(hz(root + (12 if st % 2 else 0)) * 1.006, n, 0.5)
            put(b, bar * BAR + st * S16, filt(np.pad(y, (0, 512)), 60, 1400 if st % 4 else 700, 2)[:n] * env(n, 0.004, 0.12, 0.012), 0.42)
            put(c, bar * BAR + st * S16, sh, 0.3 if st % 4 == 2 else 0.17, 0.35 * (-1) ** st)
        for q in range(4): put(c, bar * BAR + q * BEAT, ride, 0.12, -0.25)
    s["drive"] = wet(filt(b, 60, 6500, 1), plate, 0.22) * pump(0.5) + c
    # Balance, in dB RMS. Everything together stays below full scale.
    for k, db in dict(pad=-26, bass=-23.5, drums=-22.5, arp=-29, lead=-28, drive=-28).items():
        save("music_" + k, s[k] * (10 ** (db / 20) / np.sqrt(np.mean(s[k] ** 2))))


# ---------------------------------------------------------------- continuous layers
def loops():
    n = SR * 4; t = T(n)
    cyc = lambda f: round(f * 4) / 4                  # whole cycles in the loop
    hum = sum(a * np.sin(2 * np.pi * cyc(f) * t + p) for f, a, p in ((73.5, 1, 0), (110, .6, 1), (147, .5, 2), (220.5, .25, 3), (294, .12, 4)))
    texture = noise(n, 70, 420, 2) * (1 + 0.25 * np.sin(2 * np.pi * 7 * t)) * 2.2
    save("roll_low", hum * 0.28 + texture, rms=-20)
    glass = noise(n, 800, 3800, 2) * 1.5 + sum(filt(rng.standard_normal(n), f * .985, f * 1.015, 6) * a for f, a in ((1175, 1.6), (1760, 1.2), (2349, .8)))
    save("roll_high", np.vstack([glass, np.roll(glass, 1300)]), rms=-24)
    n = SR * 6; t = T(n)
    sw = 1 + 0.22 * np.sin(2 * np.pi * t / 3) + 0.15 * np.sin(2 * np.pi * t / 2 + 1)
    save("wind_low", np.vstack([noise(n, 130, 620, 2) * sw, noise(n, 130, 620, 2) * sw[::-1]]), rms=-21)
    save("wind_high", np.vstack([noise(n, 1100, 3600, 2) * sw[::-1], noise(n, 1100, 3600, 2) * sw]), rms=-26)
    n = SR * 2; y = np.zeros((2, n))
    for i, f in enumerate((146.75, 147.0, 220.5, 293.5, 294.0)):
        put(y, 0, saw(cyc2(f), n, i * 0.21) * (0.5 if i > 1 else 1), 0.4, (i % 2 * 2 - 1) * 0.6)
    y = filt(y, 100, 1500, 2) * (1 - 0.35 * (0.5 + 0.5 * np.cos(2 * np.pi * 8 * T(n))))
    save("load", y, rms=-20)
cyc2 = lambda f: round(f * 2) / 2


# ---------------------------------------------------------------- one-shots
def sweep(f0, f1, n, curve=1.0):
    x = np.linspace(0, 1, n) ** curve
    return np.sin(2 * np.pi * np.cumsum(f0 * (f1 / f0) ** x) / SR)


def whoosh(n, f0, f1, peak=0.5, width=0.18, q=0.45):
    """Noise through a moving band, by overlapping short filtered blocks."""
    y = np.zeros(n + 4096); x = rng.standard_normal(n + 4096); w = np.hanning(2049)[:-1]
    f = np.fft.rfftfreq(2048, 1 / SR)
    for i in range(0, n, 512):
        c = f0 * (f1 / f0) ** (i / n)
        h = np.exp(-0.5 * (np.log(np.maximum(f, 20) / c) / q) ** 2)
        y[i:i + 2048] += np.fft.irfft(np.fft.rfft(x[i:i + 2048] * w) * h) * w
    y = y[:n]; p = np.arange(n) / n
    e = np.where(p < peak, np.exp(-((p - peak) / width) ** 2), np.exp(-((p - peak) / (width * 1.7)) ** 2)) * env(n, 0.004, None, 0.05)
    y = y * e
    return y / np.max(np.abs(y))


def bell(m, silk, small):
    f = hz(m); n = secs(1.5 if silk else 0.6); t = T(n); y = np.zeros((2, n))
    parts = ((1, 1, .5), (2, .42, .33), (3, .2, .2), (4.01, .11, .13), (6.02, .05, .07)) if silk else ((1, 1, .2), (2, .22, .1), (3, .08, .05))
    for h, a, d in parts:
        for ch in (0, 1): y[ch] += a * np.sin(2 * np.pi * f * h * (1 + (ch - .5) * (.0012 if silk else 0)) * t) * np.exp(-t / d)
    y *= env(n, 0.0025, None, 0.1)
    if silk:                                           # little sparks after the note
        for i, (h, dl) in enumerate(((2, .06), (4, .12), (3, .18), (8, .24), (4, .32), (6, .4))):
            if f * h < 11000:
                k = secs(0.4); put(y, secs(dl), np.sin(2 * np.pi * f * h * T(k)) * env(k, 0.002, 0.075, 0.05), 0.15 * 0.85 ** i, (-1) ** i * 0.8)
        # nothing wraps: sparks end before the note does
    return wet(y, small, 0.5 if silk else 0.16, loop=False)


def fade(x, s=0.25):
    k = secs(s); x = x.copy(); x[..., -k:] *= 0.5 + 0.5 * np.cos(np.linspace(0, np.pi, k)); return x


def tune(notes, step, small, bright=1.0, d=0.35, tail=1.0):
    y = np.zeros((2, secs(step * len(notes) + tail)))
    for i, m in enumerate(notes):
        for mm in (m if isinstance(m, tuple) else (m,)):
            put(y, secs(i * step), pluck(hz(mm), secs(tail * .95), bright, d), 0.5, (-1) ** i * 0.35)
    return fade(wet(y, small, 0.45, loop=False))


def shots():
    small, big = room(1.1, 8000, 0.006, 11), room(2.6, 6000, 0.01, 12)
    n = secs(0.62); t = T(n)
    ph = 2 * np.pi * np.cumsum(44 + 72 * np.exp(-t / 0.05)) / SR
    body = np.tanh(1.5 * np.sin(ph) * env(n, 0.004, 0.17, 0.1)) + 0.5 * noise(n, 60, 380, 2) * env(n, 0.012, 0.09, 0.1)
    save("land_deep", body, peak=-3)
    y = noise(secs(0.5), 500, 4500, 1) * env(secs(0.5), 0.02, 0.1, 0.1)
    save("land_silk_air", fade(wet(y, small, 0.5, loop=False)), peak=-9)
    n = secs(0.2); t = T(n)
    save("land_rough", np.tanh(1.6 * np.sin(2 * np.pi * np.cumsum(95 + 90 * np.exp(-t / 0.012)) / SR) * env(n, 0.001, 0.05)) + 0.6 * noise(n, 150, 1100, 2) * env(n, 0.001, 0.03), peak=-4)
    for m in range(62, 96, 4):
        save("silk_%d" % m, fade(bell(m, True, small)[:, :secs(2.0)]), peak=-6)
        save("clean_%d" % m, fade(bell(m, False, small)[:, :secs(0.9)]), peak=-7)
    # Release: a spring let go, then air.
    n = secs(0.75); t = T(n)
    f = 95 + 345 * (1 - np.exp(-t / 0.07)) + 38 * np.sin(2 * np.pi * 17 * t) * np.exp(-t / 0.12)
    ph = 2 * np.pi * np.cumsum(f) / SR
    spring = (np.sin(ph) + 0.4 * np.sin(2 * ph) + 0.16 * np.sin(3 * ph)) * env(n, 0.003, 0.16, 0.1)
    kickb = np.sin(2 * np.pi * np.cumsum(50 + 110 * np.exp(-t / 0.03)) / SR) * env(n, 0.002, 0.12, 0.1)
    save("release", fade(wet(np.tanh(spring * 0.8 + kickb) + 0.55 * whoosh(n, 500, 5200, 0.12, 0.12), small, 0.28, loop=False)), peak=-3)
    # Near miss: the sound sweeps past one ear.
    n = secs(0.46); w = whoosh(n, 3400, 700, 0.36, 0.13) + 0.25 * sweep(720, 330, n) * np.exp(-((np.arange(n) / n - .36) / .14) ** 2) * env(n, .01, None, .05)
    save("miss_l", np.vstack([w, 0.16 * np.roll(w, 28)]), peak=-5); save("miss_r", np.vstack([0.16 * np.roll(w, 28), w]), peak=-5)
    save("miss_c", np.vstack([w, np.roll(w, 14)]) * 0.75, peak=-6)
    for i, base in enumerate(([62, 65, 69], [65, 69, 72], [69, 72, 74], [72, 74, 77, 81], [74, 77, 81, 84, 86])):
        y = tune(base + [(base[-1] + 12, base[0] + 12)], 0.062, small, 1.2 + i * 0.1, 0.4)
        n = y.shape[1]; k = secs(0.55); y[:, :k] += 0.22 * whoosh(k, 500, 6500, 0.5, 0.2)
        save("tier_%d" % (i + 1), y, peak=-5)
    y = tune([69, 65, 62, 50], 0.085, small, 0.55, 0.25, 0.7); save("tier_drop", filt(y, 0, 1800, 2), peak=-7)
    # Region: a deep hit under an opening chord.
    n = secs(3.4); t = T(n); y = np.zeros((2, n))
    for m in (50, 57, 62, 65, 69, 72, 81):
        for v in (-1, 1): put(y, 0, saw(hz(m) * (1 + v * 0.0022), n) * env(n, 0.5, 0.9, 0.5), 0.12, v * 0.8)
    y = filt(y, 100, 3200, 1); y += 1.1 * np.sin(2 * np.pi * np.cumsum(36 + 60 * np.exp(-t / 0.09)) / SR) * env(n, 0.004, 0.5, 0.3)
    k = secs(1.6); y[:, :k] += 0.3 * whoosh(k, 300, 7000, 0.4, 0.22)
    save("region", fade(wet(y, big, 0.6, loop=False), 0.8)[:, :secs(4.5)], peak=-4)
    save("record", tune([65, 69, 72, 77, 81, 84, (77, 81, 89)], 0.085, big, 1.35, 0.6, 1.6), peak=-4)
    # Catch ramp: planks of light rattling open, faster and higher.
    y = np.zeros((2, secs(1.1))); at = 0.0
    for i, m in enumerate([62, 65, 69, 74, 77, 81, 86, 89, 93, 98]):
        put(y, secs(at), pluck(hz(m), secs(0.25), 1.0, 0.07), 0.4, -0.7 + i * 0.15); at += 0.085 * 0.86 ** i
    k = secs(0.7); y[:, :k] += 0.35 * whoosh(k, 350, 4200, 0.55, 0.2)
    save("catch", fade(wet(y, small, 0.4, loop=False)), peak=-6)
    n = secs(0.8)
    save("slow_in", fade(wet((sweep(420, 58, n, 0.6) * 0.7 + 0.5 * whoosh(n, 4500, 200, 0.18, 0.2)) * env(n, 0.01, 0.35, 0.2), big, 0.4, loop=False), 0.6), peak=-6)
    n = secs(0.55)
    save("slow_out", fade(wet((sweep(75, 480, n, 1.6) * 0.5 + 0.7 * whoosh(n, 250, 5200, 0.75, 0.22)) * env(n, 0.05, None, 0.06), small, 0.35, loop=False)), peak=-6)
    n = secs(0.9)
    save("boost", fade(wet(np.tanh(1.3 * sweep(70, 260, n, 0.5) * env(n, 0.005, 0.25, 0.2)) + 0.8 * whoosh(n, 400, 6500, 0.22, 0.16), small, 0.3, loop=False)), peak=-4)
    n = secs(0.4); w = whoosh(n, 900, 3800, 0.4, 0.17)
    y = tune([74, 81], 0.05, small, 1.2, 0.2, 0.5); y[:, :n] += 0.5 * w; save("pass_up", y, peak=-7)
    w = whoosh(n, 3000, 500, 0.35, 0.17); y = tune([65, 62], 0.07, small, 0.6, 0.16, 0.4); y[:, :n] += 0.6 * w; save("pass_down", y, peak=-9)
    y = pluck(hz(86), secs(0.2), 1.1, 0.06) + 0.6 * pluck(hz(93), secs(0.2), 1.1, 0.05); save("full", y, peak=-14)


# ---------------------------------------------------------------- glass walls and gaps
def shard(f, d, n):
    """One piece of glass ringing: a few stretched partials, very short."""
    t = T(n); y = np.zeros(n)
    for h, a in ((1, 1), (2.32, .55), (3.87, .3), (5.21, .16)):
        if f * h < 15000: y += a * np.sin(2 * np.pi * f * h * t + rng.random() * 6.28) * np.exp(-t * h ** 0.7 / d)
    return y * env(n, 0.0006, None, 0.004)


def glass():
    small, big = room(0.9, 9000, 0.004, 21), room(2.2, 7000, 0.012, 22)
    for v in range(5):                                # five different breaks
        n = secs(1.5); y = np.zeros((2, n)); t = T(n)
        # The hit: one bright crack, a second one a moment later, then the pane giving way.
        k = secs(0.09); crack = noise(k, 2200, 13000, 2) * env(k, 0.0004, 0.011, 0.02)
        put(y, 0, crack, 1.0); put(y, secs(0.012 + 0.004 * v), crack[::-1] * env(k, 0.0004, 0.016, 0.02), 0.45, 0.4 * (-1) ** v)
        k = secs(0.5); put(y, secs(0.004), noise(k, 1400, 7500, 1) * env(k, 0.002, 0.075, 0.1), 0.6)
        # Shards: dense at first, then thinning out, flying wide, smaller pieces later.
        count = 46 + 4 * v
        for i in range(count):
            u = (i + rng.random()) / count; at = 0.004 + 0.95 * u ** 2.1
            f = 1500 * 2 ** (rng.random() * 1.5 + 0.9 * u); k = secs(0.05 + 0.16 * rng.random())
            put(y, secs(at), shard(f, 0.016 + 0.05 * rng.random(), k), 0.36 * (1 - 0.7 * u) * (0.5 + 0.5 * rng.random()), rng.uniform(-1, 1) * (0.35 + 0.65 * u))
        # Body: the ball going through, felt more than heard.
        f0 = 50 + 3 * v
        ph = 2 * np.pi * np.cumsum(f0 + 135 * np.exp(-t / 0.022)) / SR
        put(y, 0, np.tanh(1.7 * np.sin(ph) * env(n, 0.0015, 0.12, 0.1)), 0.68)
        k = secs(0.25); put(y, 0, noise(k, 160, 800, 2) * env(k, 0.002, 0.045, 0.05), 0.5)
        y[:, -secs(0.2):] *= np.linspace(1, 0, secs(0.2))
        # Tame the 2.5 to 5 kHz range, it hurts at high speed when repeated.
        y = y - 0.3 * filt(y, 2600, 5200, 2)
        save("smash_%d" % (v + 1), fade(np.tanh(1.15 * wet(wet(y, small, 0.32, loop=False), big, 0.13, loop=False)), 0.6)[:, :secs(2.2)], peak=-3)
    # A gap threaded: air squeezed past on both sides at once, very quick, brightest at the narrow point.
    for v in range(3):
        n = secs(0.3); a = whoosh(n, 2100 + 300 * v, 7600 + 500 * v, 0.13, 0.085, 0.4); b = whoosh(n, 2300 + 300 * v, 6900 + 500 * v, 0.17, 0.085, 0.4)
        s = sweep(620 + 60 * v, 3000 + 200 * v, n, 0.7) * np.exp(-((np.arange(n) / n - .16) / .09) ** 2) * env(n, .008, None, .05)
        save("thread_%d" % (v + 1), fade(wet(np.vstack([a + 0.22 * s, b + 0.22 * s]), small, 0.25, loop=False), 0.2)[:, :secs(0.8)], peak=-6)


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    what = sys.argv[1:] or ["stems", "loops", "shots", "glass"]
    for w in what: globals()[w]()
    # "keep": Godot ships the plain files, so the exported game loads exactly what the editor loads.
    for f in os.listdir(OUT):
        if f.endswith(".wav"):
            with open(os.path.join(OUT, f + ".import"), "w", newline="\n") as k: k.write('[remap]\n\nimporter="keep"\n')
