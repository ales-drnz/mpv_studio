#!/usr/bin/env python3
"""Measures what FFmpeg's modulating filters, echoes and shapers put out.

A steady level shows an oscillator's gain, a ramp its delay, an impulse an
echo's repeats, a ramp from -1 to 1 a shaper's curve. Writes
test/audio/shapes_truth.json for test/effects/stage_plot_test.dart. Needs
numpy.
"""
import json
import pathlib
import subprocess

import numpy as np

FS = 48000


def run(af, x):
    r = subprocess.run(
        ['ffmpeg', '-v', 'error', '-f', 'f64le', '-ar', str(FS), '-ac', '2',
         '-i', '-', '-af', af, '-f', 'f64le', '-'],
        input=np.stack([x, x], 1).astype('<f8').tobytes(),
        capture_output=True)
    if r.returncode or not r.stdout:
        raise SystemExit(f'{af}: {r.stderr.decode()}')
    return np.frombuffer(r.stdout, '<f8').reshape(-1, 2)


def gain(af, period):
    """The gain in % over one period, left and right."""
    n = round(period * FS / 1000)
    y = run(af, np.full(FS * 3, .1)) * 1000
    at = [(k + .5) / 20 for k in range(20)]
    return dict(af=af, kind='gain', at=[a * period for a in at],
                left=[round(y[round(a * n), 0], 3) for a in at],
                right=[round(y[round(a * n), 1], 3) for a in at])


def delay(af, period, wet=1.):
    """The delay in ms over the second period, from a ramp's lag."""
    n = round(period * FS / 1000)
    slope = 1e-6
    x = np.arange(FS * 4) * slope
    y = run(af, x)
    at = [(k + .5) / 20 for k in range(20)]
    idx = [n + round(a * n) for a in at]
    lag = lambda c: [round((x[i] - y[i, c]) / slope / wet * 1000 / FS, 3)
                     for i in idx]
    return dict(af=af, kind='delay', at=[a * period for a in at],
                left=lag(0), right=lag(1))


def taps(af):
    """Where an impulse comes back, in ms, and how loud."""
    x = np.zeros(FS)
    x[0] = .5
    y = run(af, x)[:, 0] / .5
    at = [i for i in np.nonzero(np.abs(y) > 1e-3)[0]]
    return dict(af=af, kind='taps', at=[round(i * 1000 / FS, 3) for i in at],
                level=[round(float(y[i]), 4) for i in at])


def shape(af):
    """What comes out for -1 to 1."""
    x = np.linspace(-1, 1, 2001)
    y = run(af, x)[:, 0]
    at = range(0, 2001, 100)
    return dict(af=af, kind='shape', at=[round(float(x[i]), 3) for i in at],
                left=[round(float(y[i]), 4) for i in at])


CASES = [
    gain('tremolo=f=5:d=0.5', 200),
    gain('tremolo=f=2:d=0.9', 500),
    gain('apulsator=mode=sine:hz=2', 500),
    gain('apulsator=mode=triangle:hz=2:amount=0.6:offset_r=0.25', 500),
    gain('apulsator=mode=square:timing=ms:ms=400', 400),
    gain('apulsator=mode=sawup:timing=bpm:bpm=120:width=1.5', 500),
    gain('apulsator=mode=sawdown:hz=1:width=0.5', 1000),
    delay('vibrato=f=5:d=0.5', 200),
    delay('flanger=delay=2:depth=4:regen=0:width=100:speed=1:phase=25', 1000,
          .5),
    delay('flanger=delay=0:depth=6:regen=0:width=100:speed=2:phase=0'
          ':shape=triangular', 500, .5),
    taps('aecho=0.8:0.5:60|250:0.5|0.3'),
    shape('acontrast=contrast=33'),
    shape('acontrast=contrast=90'),
]

if __name__ == '__main__':
    path = (pathlib.Path(__file__).resolve().parents[2] / 'test' / 'audio' /
            'shapes_truth.json')
    path.write_text('[\n%s\n]\n' % ',\n'.join(json.dumps(c) for c in CASES))
    print(len(CASES), 'cases')
