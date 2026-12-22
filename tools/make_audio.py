"""
Outbreak Squad sound designer: synthesizes every sound effect and music loop from scratch
(no samples), then encodes them to .ogg in assets/audio/.

Run: python3 tools/make_audio.py   (needs numpy, scipy, ffmpeg)
"""
import os
import subprocess
import tempfile

import numpy as np
from scipy.io import wavfile
from scipy.signal import butter, lfilter

SR = 44100
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "audio")
rng = np.random.default_rng(7)


# ---------------------------------------------------------------- building blocks
def t_(dur):
    return np.arange(int(SR * dur)) / SR


def noise(dur):
    return rng.uniform(-1, 1, int(SR * dur))


def env(n, a=0.002, d=0.1, s=0.0, r=0.05, hold=0.0):
    """attack / decay / sustain level / release, in seconds; n = samples"""
    out = np.zeros(n)
    ai, di, hi, ri = int(a * SR), int(d * SR), int(hold * SR), int(r * SR)
    i = 0
    seg = min(ai, n - i); out[i:i + seg] = np.linspace(0, 1, seg, endpoint=False); i += seg
    seg = min(di, n - i); out[i:i + seg] = np.linspace(1, s, seg, endpoint=False); i += seg
    seg = min(hi, n - i); out[i:i + seg] = s; i += seg
    seg = min(ri, n - i); out[i:i + seg] = np.linspace(s, 0, seg, endpoint=False); i += seg
    return out


def expdecay(n, tau):
    return np.exp(-np.arange(n) / (tau * SR))


def lp(x, hz, order=2):
    b, a = butter(order, min(hz / (SR / 2), 0.99), "low")
    return lfilter(b, a, x)


def hp(x, hz, order=2):
    b, a = butter(order, min(hz / (SR / 2), 0.99), "high")
    return lfilter(b, a, x)


def bp(x, lo, hi, order=2):
    b, a = butter(order, [lo / (SR / 2), min(hi / (SR / 2), 0.99)], "band")
    return lfilter(b, a, x)


def sweep(f0, f1, dur, shape="sine"):
    f = np.geomspace(f0, f1, int(SR * dur))
    ph = 2 * np.pi * np.cumsum(f) / SR
    if shape == "saw":
        return 2 * ((ph / (2 * np.pi)) % 1.0) - 1
    if shape == "square":
        return np.sign(np.sin(ph))
    return np.sin(ph)


def tone(freq, dur, shape="sine", detune=0.0):
    t = t_(dur)
    out = np.zeros_like(t)
    for d in ([0.0] if detune == 0 else [-detune, 0.0, detune]):
        ph = 2 * np.pi * freq * (1 + d) * t
        if shape == "saw":
            out += 2 * ((ph / (2 * np.pi)) % 1.0) - 1
        elif shape == "square":
            out += np.sign(np.sin(ph))
        elif shape == "tri":
            out += 2 * np.abs(2 * ((ph / (2 * np.pi)) % 1.0) - 1) - 1
        else:
            out += np.sin(ph)
    return out / (1 if detune == 0 else 3)


def dist(x, amt):
    return np.tanh(x * amt) / np.tanh(amt)


def mix(*parts):
    n = max(len(p) for p in parts)
    out = np.zeros(n)
    for p in parts:
        out[:len(p)] += p
    return out


def reverb(x, wet=0.25, room=0.45):
    """cheap feedback-delay reverb"""
    out = np.concatenate([x, np.zeros(int(SR * 1.2))])
    for d, g in ((0.029, 0.7), (0.037, 0.65), (0.041, 0.6), (0.053, 0.55)):
        di = int(d * SR)
        buf = np.zeros_like(out)
        for k in range(1, 12):
            seg = out[: len(out) - di * k] * (g * room) ** k
            buf[di * k:] += seg
        out = out + buf * wet / 4
    return lp(out, 7000)


def save(name, x, gain=0.9):
    x = np.asarray(x, float)
    peak = np.max(np.abs(x)) or 1.0
    x = x / peak * gain
    # tiny fade out so nothing clicks
    f = min(len(x), int(0.005 * SR))
    x[-f:] *= np.linspace(1, 0, f)
    os.makedirs(OUT, exist_ok=True)
    with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as tmp:
        wavfile.write(tmp.name, SR, (x * 32767).astype(np.int16))
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", tmp.name, "-c:a", "libvorbis", "-q:a", "4",
                        os.path.join(OUT, name + ".ogg")], check=True)
    os.unlink(tmp.name)
    print(f"  {name:16s} {len(x) / SR:5.2f}s")


# ---------------------------------------------------------------- sound effects
def gunshot(low=1.0):
    n = int(SR * 0.22)
    crack = hp(noise(0.22), 1800) * expdecay(n, 0.012)
    body = lp(noise(0.22), 2500 * low) * expdecay(n, 0.04)
    thump = sweep(160 * low, 45, 0.22) * expdecay(n, 0.05)
    return dist(mix(crack * 0.8, body * 0.9, thump * 0.9), 2.0)


def flesh_hit():
    n = int(SR * 0.12)
    return dist(lp(noise(0.12), 900) * expdecay(n, 0.025) + sweep(220, 70, 0.12) * expdecay(n, 0.03) * 0.6, 2.5)


def zombie_die(v):
    n = int(SR * 0.45)
    squish = bp(noise(0.45), 200, 1400) * expdecay(n, 0.08)
    gurgle = np.sin(2 * np.pi * np.cumsum(90 + 40 * np.sin(np.arange(n) / SR * 2 * np.pi * (18 + v * 5))) / SR)
    groan = lp(tone(85 + v * 12, 0.45, "saw") * (1 + 0.5 * gurgle), 700) * env(n, 0.02, 0.1, 0.5, 0.3)
    return dist(mix(squish, groan * 0.7), 1.8)


def groan(v):
    dur = 1.3 + v * 0.2
    n = int(SR * dur)
    f0 = 70 + v * 9
    vib = 1 + 0.06 * np.sin(2 * np.pi * (5 + v) * np.arange(n) / SR)
    ph = 2 * np.pi * np.cumsum(f0 * vib * np.linspace(1.0, 0.85, n)) / SR
    src = 2 * ((ph / (2 * np.pi)) % 1.0) - 1 + 0.4 * noise(dur)
    vowel = bp(src, 300, 900) * 0.8 + bp(src, 900, 1600) * 0.4  # throaty "uhhh"
    return reverb(dist(vowel * env(n, 0.15, 0.3, 0.7, 0.5, hold=dur - 1.0), 2.0), wet=0.3)


def boss_roar():
    dur = 2.0
    n = int(SR * dur)
    f = np.geomspace(90, 55, n) * (1 + 0.08 * np.sin(2 * np.pi * 7 * np.arange(n) / SR))
    ph = 2 * np.pi * np.cumsum(f) / SR
    src = (2 * ((ph / (2 * np.pi)) % 1.0) - 1) + 0.8 * noise(dur)
    roar = mix(bp(src, 150, 700), bp(src, 700, 2500) * 0.5) * env(n, 0.08, 0.3, 0.8, 0.9, hold=0.7)
    sub = np.sin(2 * np.pi * np.cumsum(np.geomspace(55, 35, n)) / SR) * env(n, 0.05, 0.3, 0.6, 1.0, hold=0.6)
    return reverb(dist(roar * 1.4 + sub, 3.0), wet=0.4, room=0.55)


def impact():
    n = int(SR * 1.2)
    boom = sweep(120, 30, 1.2) * expdecay(n, 0.35)
    crunch = lp(noise(1.2), 1500) * expdecay(n, 0.12)
    return reverb(dist(boom + crunch * 0.6, 2.5), wet=0.35)


def chime_up():
    out = []
    for i, f in enumerate([660, 880, 1320]):
        n = int(SR * 0.35)
        out.append(np.concatenate([np.zeros(int(SR * 0.06 * i)), (tone(f, 0.35) + 0.3 * tone(f * 2, 0.35)) * expdecay(n, 0.12)]))
    return reverb(mix(*out), wet=0.25)


def buzz_down():
    n = int(SR * 0.45)
    return lp(sweep(330, 110, 0.45, "square") * env(n, 0.005, 0.1, 0.6, 0.3), 1800)


def tick():
    n = int(SR * 0.06)
    return (tone(1500, 0.06) + 0.4 * tone(2250, 0.06)) * expdecay(n, 0.015)


def ui_click():
    n = int(SR * 0.08)
    return mix(hp(noise(0.08), 3000) * expdecay(n, 0.006) * 0.6, tone(900, 0.08) * expdecay(n, 0.02))


def ui_confirm():
    a = tone(587, 0.12, "tri") * expdecay(int(SR * 0.12), 0.05)
    b = tone(880, 0.22, "tri") * expdecay(int(SR * 0.22), 0.08)
    return reverb(np.concatenate([a, b]), wet=0.2)


def coin():
    n = int(SR * 0.4)
    a = (tone(1318, 0.08) + 0.4 * tone(2636, 0.08)) * expdecay(int(SR * 0.08), 0.03)
    b = (tone(1760, 0.32) + 0.4 * tone(3520, 0.32)) * expdecay(int(SR * 0.32), 0.1)
    return reverb(np.concatenate([a, b]), wet=0.2)


def squad_hurt():
    n = int(SR * 0.2)
    return dist(lp(noise(0.2), 600) * expdecay(n, 0.04) + sweep(140, 60, 0.2) * expdecay(n, 0.06), 2.0)


def victory():
    notes = [(523, 0.0), (659, 0.12), (784, 0.24), (1046, 0.36)]
    parts = []
    for f, st in notes:
        n = int(SR * 1.6)
        v = (tone(f, 1.6, "saw", 0.004) * 0.5 + tone(f, 1.6, "tri")) * env(n, 0.01, 0.3, 0.5, 1.0, hold=0.3)
        parts.append(np.concatenate([np.zeros(int(SR * st)), lp(v, 3500)]))
    chord = mix(*parts)
    drums = np.concatenate([np.zeros(int(SR * 0.36)), sweep(150, 40, 0.5) * expdecay(int(SR * 0.5), 0.12)])
    return reverb(mix(chord, drums * 0.8), wet=0.35, room=0.5)


def defeat():
    notes = [(392, 0.0), (349, 0.3), (311, 0.6), (233, 0.9)]
    parts = []
    for f, st in notes:
        n = int(SR * 1.4)
        v = tone(f, 1.4, "saw", 0.006) * env(n, 0.02, 0.4, 0.4, 0.8, hold=0.2)
        parts.append(np.concatenate([np.zeros(int(SR * st)), lp(v, 1400)]))
    return reverb(mix(*parts), wet=0.45, room=0.6)


def whoosh():
    n = int(SR * 0.6)
    return bp(noise(0.6), 300, 3000) * np.sin(np.linspace(0, np.pi, n)) ** 2


# ---------------------------------------------------------------- music
def kick(n):
    return sweep(140, 40, n / SR) * expdecay(n, 0.09)


def snare(n):
    return hp(noise(n / SR), 1500) * expdecay(n, 0.07) + tone(190, n / SR) * expdecay(n, 0.03) * 0.5


def hat(n):
    return hp(noise(n / SR), 7000) * expdecay(n, 0.015)


def battle_music():
    """driving dark synth loop, 112 bpm, 8 bars"""
    bpm = 112
    beat = 60 / bpm
    bars = 8
    total = int(SR * beat * 4 * bars)
    out = np.zeros(total)
    step = int(SR * beat / 4)  # 16th notes
    roots = [55.0, 55.0, 49.0, 52.0, 55.0, 55.0, 41.2, 46.2]  # A A G G# A A E F#  (low)
    for bar in range(bars):
        r = roots[bar]
        for s16 in range(16):
            i = (bar * 16 + s16) * step
            # pulsing bass on 8ths
            if s16 % 2 == 0:
                n = step * 2
                b = lp(tone(r, n / SR, "saw", 0.003), 500 + 300 * (s16 % 4 == 0)) * env(n, 0.003, 0.15, 0.3, 0.05)
                out[i:i + n] += b[: total - i] * 0.55
            if s16 % 4 == 0:
                n = step * 4
                out[i:i + n] += kick(n)[: total - i] * (0.9 if s16 % 8 == 0 else 0.6)
            if s16 % 8 == 4:
                n = step * 4
                out[i:i + n] += snare(n)[: total - i] * 0.45
            if s16 % 2 == 1:
                n = step
                out[i:i + n] += hat(n)[: total - i] * 0.18
        # dark pad chord across the bar
        n = step * 16
        pad = mix(tone(r * 4, n / SR, "saw", 0.006), tone(r * 4 * 1.189, n / SR, "saw", 0.006) * 0.7, tone(r * 6, n / SR, "saw", 0.006) * 0.5)
        pad = lp(pad, 1200) * env(n, 0.3, 0.5, 0.6, 0.4, hold=1.0)
        i = bar * 16 * step
        out[i:i + n] += pad[: total - i] * 0.12
    # eerie lead every other bar
    lead_notes = [880, 0, 784, 830, 880, 0, 659, 740]
    for bar, f in enumerate(lead_notes):
        if f == 0:
            continue
        n = step * 12
        ld = lp(tone(f, n / SR, "square"), 2200) * env(n, 0.02, 0.4, 0.4, 0.3, hold=0.2)
        ld *= 1 + 0.02 * np.sin(2 * np.pi * 6 * np.arange(n) / SR)
        i = bar * 16 * step + step * 2
        out[i:i + n] += ld[: total - i] * 0.07
    return reverb(out, wet=0.15)[:total]


def menu_music():
    """slow, tense ambient loop"""
    dur = 24.0
    n = int(SR * dur)
    out = np.zeros(n)
    chords = [(110, 130.8, 164.8), (98, 123.5, 146.8), (87.3, 110, 130.8), (103.8, 123.5, 155.6)]
    seg = n // 4
    for k, ch in enumerate(chords):
        x = mix(*[tone(f, seg / SR + 2.0, "saw", 0.005) for f in ch])
        x = lp(x, 700) * env(len(x), 1.5, 1.0, 0.8, 2.0, hold=seg / SR - 2.0)
        i = k * seg
        out[i:i + len(x)] += x[: n - i] * 0.25
    drone = lp(noise(dur), 200) * 0.25 + tone(55, dur) * 0.3
    heartbeat = np.zeros(n)
    for b in np.arange(0, dur, 1.6):
        i = int(b * SR)
        hb = kick(int(SR * 0.3)) * 0.5
        heartbeat[i:i + len(hb)] += hb[: n - i]
        i2 = i + int(0.22 * SR)
        heartbeat[i2:i2 + len(hb)] += hb[: n - i2] * 0.6
    return reverb(out + drone + lp(heartbeat, 300), wet=0.4, room=0.6)[:n]


def main():
    save("shot", gunshot(), 0.8)
    save("shot_heavy", gunshot(0.6), 0.9)
    save("hit", flesh_hit(), 0.7)
    for v in range(3):
        save(f"zdie{v}", zombie_die(v), 0.75)
        save(f"groan{v}", groan(v), 0.8)
    save("boss_roar", boss_roar())
    save("impact", impact())
    save("gate_good", chime_up(), 0.8)
    save("gate_bad", buzz_down(), 0.7)
    save("tick", tick(), 0.5)
    save("click", ui_click(), 0.7)
    save("confirm", ui_confirm(), 0.8)
    save("coin", coin(), 0.7)
    save("hurt", squad_hurt(), 0.7)
    save("victory", victory())
    save("defeat", defeat())
    save("whoosh", whoosh(), 0.6)
    save("music_battle", battle_music(), 0.85)
    save("music_menu", menu_music(), 0.8)


if __name__ == "__main__":
    main()
