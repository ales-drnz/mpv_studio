#!/usr/bin/env python3
"""Writes the impulse responses the app bundles in assets/irs/, made here
from formulas so they carry no third party's license:

- room.wav, hall.wav: stereo reverbs, the dry sound at sample 0, then
  early reflections and a decaying tail, decorrelated left and right.
- cabinet.wav: a mono guitar speaker cabinet, a band of 80 Hz to 5 kHz
  with the bumps of a closed 12-inch box.
- head_<SPEAKER>.wav: stereo HRIRs (left ear, right ear) of a spherical
  head for the speakers of a 7.1 layout: Woodworth's interaural delay and
  Brown and Duda's head shadow.

Float WAV at 48 kHz. Run from the app's root: python3 tool/irs/generate_irs.py
"""
import math
import os
import struct

import numpy as np

RATE = 48000
OUT = os.path.join('assets', 'irs')


def write_wav(name, channels):
    data = np.stack(channels, axis=1).astype('<f4')
    n, c = data.shape
    body = data.tobytes()
    fmt = struct.pack('<HHIIHH', 3, c, RATE, RATE * c * 4, c * 4, 32)
    riff = b'WAVE' + b'fmt ' + struct.pack('<I', len(fmt)) + fmt
    riff += b'data' + struct.pack('<I', len(body)) + body
    with open(os.path.join(OUT, name), 'wb') as f:
        f.write(b'RIFF' + struct.pack('<I', len(riff)) + riff)


def one_pole_lowpass(x, hz):
    a = math.exp(-2 * math.pi * hz / RATE)
    y = np.empty_like(x)
    acc = 0.0
    for i, v in enumerate(x):
        acc = (1 - a) * v + a * acc
        y[i] = acc
    return y


def reverb(seconds, rt60, predelay_ms, reflections, damping_hz, seed,
           tail_energy):
    rng = np.random.default_rng(seed)
    n = int(seconds * RATE)
    t = np.arange(n) / RATE
    out = []
    for side in range(2):
        tail = rng.standard_normal(n)
        tail *= 10 ** (-3 * t / rt60)  # -60 dB at rt60
        start = int(predelay_ms / 1000 * RATE)
        tail[:start] = 0
        # Darker as it decays: high frequencies die first.
        tail = 0.6 * one_pole_lowpass(tail, damping_hz) + 0.4 * tail * np.exp(
            -t / (rt60 / 6)
        )
        # The tail's energy against the dry sound's, which is 1.
        tail *= math.sqrt(tail_energy / max(np.sum(tail**2), 1e-12))
        for k, (ms, gain) in enumerate(reflections):
            at = int((ms + 0.7 * side * (k % 3)) / 1000 * RATE)
            if at < n:
                tail[at] += gain * (1 if (k + side) % 2 == 0 else -1)
        tail[0] = 1.0  # the dry sound
        out.append(tail)
    return out


def cabinet():
    """A closed 12-inch cabinet as a magnitude curve (a high-pass at 80 Hz,
    a low-pass at 5 kHz, the box's bumps and the cone's dip), made
    minimum-phase through the cepstrum."""
    n = 8192
    f = np.fft.rfftfreq(n, 1 / RATE)
    f[0] = 1e-3
    db = np.zeros_like(f)
    db += 20 * np.log10(1 / np.sqrt(1 + (80 / f) ** 4))  # 2nd-order high-pass
    db += 20 * np.log10(1 / np.sqrt(1 + (f / 5000) ** 8))  # 4th-order low-pass
    for hz, gain, octaves in [(110, 4, 0.6), (750, -4, 0.8), (2400, 5, 0.7),
                              (3600, 3, 0.4)]:
        db += gain * np.exp(-0.5 * (np.log2(f / hz) / (octaves / 2)) ** 2)
    mag = 10 ** (db / 20)
    # Minimum phase: fold the real cepstrum of the log magnitude.
    full = np.concatenate([mag, mag[-2:0:-1]])
    cep = np.fft.ifft(np.log(np.maximum(full, 1e-9))).real
    fold = np.zeros(len(full))
    fold[0] = cep[0]
    fold[1:len(full) // 2] = 2 * cep[1:len(full) // 2]
    fold[len(full) // 2] = cep[len(full) // 2]
    ir = np.fft.ifft(np.exp(np.fft.fft(fold))).real[:2048]
    ir *= np.hanning(4096)[2048:]  # fade the end
    ir /= np.abs(np.fft.rfft(ir, 8192)).max()  # its loudest frequency at 0 dB
    return [ir]


# Azimuths in degrees, positive to the right, of the 7.1 layout.
SPEAKERS = {
    'FL': -30, 'FR': 30, 'FC': 0, 'LFE': 0,
    'BL': -135, 'BR': 135, 'SL': -90, 'SR': 90,
}
HEAD_RADIUS = 0.0875
SOUND = 343.0
HRIR_LEN = 256


def frac_delay(n, delay):
    """[delay] samples of delay, fractional, as a Hann-windowed sinc [n]
    long."""
    k = np.arange(n) - delay
    window = np.where(np.abs(k) < 16, 0.5 * (1 + np.cos(np.pi * k / 16)), 0)
    return np.sinc(k) * window


def head_shadow(incidence_deg):
    """Brown and Duda's head shadow at an angle of incidence from the ear:
    a one-pole one-zero filter, as its impulse response."""
    w0 = SOUND / HEAD_RADIUS
    alpha = 1.05 + 0.95 * math.cos(math.radians(incidence_deg * 180 / 150))
    t = 1 / RATE
    # Bilinear transform of (1 + s*alpha/(2 w0)) / (1 + s/(2 w0)).
    b0 = (2 * w0 * t + 2 * alpha) / (2 * w0 * t + 2)
    b1 = (2 * w0 * t - 2 * alpha) / (2 * w0 * t + 2)
    a1 = (2 * w0 * t - 2) / (2 * w0 * t + 2)
    h = np.zeros(HRIR_LEN)
    x_prev = y_prev = 0.0
    for i in range(HRIR_LEN):
        x = 1.0 if i == 0 else 0.0
        y = b0 * x + b1 * x_prev - a1 * y_prev
        h[i] = y
        x_prev, y_prev = x, y
    return h


def hrir(azimuth):
    ears = []
    for ear in (-90, 90):
        incidence = abs((azimuth - ear + 180) % 360 - 180)
        # Woodworth: straight to the near side, around the head to the far.
        theta = math.radians(incidence)
        if theta < math.pi / 2:
            path = -HEAD_RADIUS * math.cos(theta)
        else:
            path = HEAD_RADIUS * (theta - math.pi / 2)
        delay = 32 + path / SOUND * RATE
        ear_ir = np.convolve(frac_delay(HRIR_LEN, delay), head_shadow(incidence))
        ears.append(ear_ir[:HRIR_LEN])
    peak = max(np.abs(np.fft.rfft(e, 4096)).max() for e in ears)
    return [e / peak for e in ears]


def main():
    os.makedirs(OUT, exist_ok=True)
    write_wav('room.wav', reverb(
        0.6, 0.45, 3, [(4.1, 0.42), (6.3, 0.35), (9.8, 0.28), (13.5, 0.2)],
        6000, 1, 0.5,
    ))
    write_wav('hall.wav', reverb(
        2.6, 2.1, 22, [(19, 0.3), (27, 0.26), (38, 0.22), (51, 0.18),
                       (66, 0.14)],
        3500, 2, 1.0,
    ))
    write_wav('cabinet.wav', cabinet())
    for name, az in SPEAKERS.items():
        write_wav(f'head_{name}.wav', hrir(az))


if __name__ == '__main__':
    main()
