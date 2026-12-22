#!/usr/bin/env python3
"""Measures the level FFmpeg's dynamics filters put out for each level in.

A square wave, whose peak and RMS are the same, at each level until the
filter settles; writes test/audio/dynamics_truth.json for
test/audio/dynamics_test.dart. Needs numpy.
"""
import json
import pathlib
import subprocess
from concurrent.futures import ThreadPoolExecutor

import numpy as np

FS = 48000
LEVELS = [-60, -48, -40, -34, -30, -26, -22, -20, -18, -16, -14, -12, -9, -6,
          -3, -1]
DB = lambda v: 10 ** (v / 20)

C = 'attack=5:release=50'
CASES = [
    ('comp', f'acompressor=threshold={DB(-18)}:ratio=4:knee={DB(6)}:{C}',
     dict(threshold=-18, ratio=4, knee=6)),
    ('comp', f'acompressor=threshold={DB(-24)}:ratio=3:knee={DB(12)}:{C}'
     f':makeup={DB(6)}:mix=0.5:level_in={DB(3)}',
     dict(threshold=-24, ratio=3, knee=12, makeup=6, mix=.5, levelIn=3)),
    ('comp', f'acompressor=threshold={DB(-24)}:ratio=2:knee={DB(9)}:{C}'
     ':mode=upward:detection=peak',
     dict(threshold=-24, ratio=2, knee=9, upward=True)),
    ('gate', f'agate=threshold={DB(-18)}:ratio=2:knee={DB(9)}'
     f':range={DB(-24)}:{C}',
     dict(threshold=-18, ratio=2, knee=9, range=-24, rms=True)),
    ('gate', f'agate=threshold={DB(-20)}:ratio=3:knee={DB(6)}'
     f':range={DB(-40)}:{C}:detection=peak:makeup={DB(3)}',
     dict(threshold=-20, ratio=3, knee=6, range=-40, rms=False, makeup=3)),
    ('limit', f'alimiter=limit={DB(-9)}:level=0:{C}', dict(limit=-9,
                                                           level=False)),
    ('limit', f'alimiter=limit={DB(-9)}:level=1:level_in={DB(3)}'
     f':level_out={DB(-1)}:{C}',
     dict(limit=-9, level=True, levelIn=3, levelOut=-1)),
    ('compand', 'compand=attacks=0.01:decays=0.05'
     ':points=-70/-70|-40/-30|-20/-12|0/-6',
     dict(points=[[-70, -70], [-40, -30], [-20, -12], [0, -6]])),
    ('compand', 'compand=attacks=0.01:decays=0.05'
     ':points=-60/-80|-30/-20:soft-knee=8:gain=-3',
     dict(points=[[-60, -80], [-30, -20]], softKnee=8, gain=-3)),
] + [
    ('clip', f'asoftclip=type={t}:threshold=0.5:output=0.9:param=1.5',
     dict(type=t, threshold=.5, output=.9, param=1.5))
    for t in ['hard', 'tanh', 'atan', 'cubic', 'exp', 'alg', 'quintic',
              'sin', 'erf']
]


def level(af, db):
    t = np.arange(FS * 2)
    x = DB(db) * np.where((t // 240) % 2, -1.0, 1.0)
    r = subprocess.run(
        ['ffmpeg', '-v', 'error', '-f', 'f64le', '-ar', str(FS), '-ac', '2',
         '-i', '-', '-af', af, '-f', 'f64le', '-'],
        input=np.stack([x, x], 1).astype('<f8').tobytes(),
        capture_output=True)
    if r.returncode or not r.stdout:
        raise SystemExit(f'{af}: {r.stderr.decode()}')
    y = np.frombuffer(r.stdout, '<f8').reshape(-1, 2)[:, 0]
    y = y[int(FS * 1.5):int(FS * 1.9)]
    return round(float(20 * np.log10(np.median(np.abs(y)) + 1e-12)), 3)


if __name__ == '__main__':
    jobs = [(af, db) for _, af, _ in CASES for db in LEVELS]
    with ThreadPoolExecutor(6) as pool:
        got = list(pool.map(lambda j: level(*j), jobs))
    n = len(LEVELS)
    cases = [dict(engine=e, af=af, p=p, out=got[i * n:(i + 1) * n])
             for i, (e, af, p) in enumerate(CASES)]
    path = (pathlib.Path(__file__).resolve().parents[2] / 'test' / 'audio' /
            'dynamics_truth.json')
    path.write_text('{"in": %s, "cases": [\n%s\n]}\n' % (
        json.dumps(LEVELS), ',\n'.join(json.dumps(c) for c in cases)))
    print(f'{len(cases)} cases in {path}')
