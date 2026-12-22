#!/usr/bin/env python3
"""Measures what FFmpeg's filters really do to each frequency.

Runs each case below through the ffmpeg on the PATH (an impulse, or a sine
at each frequency for a filter that adapts) and writes the levels in dB to
test/audio/filter_truth.json, which test/audio/filter_response_test.dart
holds the app's own curves against. Needs numpy.
"""
import json
import pathlib
import subprocess
from concurrent.futures import ThreadPoolExecutor

import numpy as np

FREQS = [20, 31, 50, 80, 125, 200, 315, 500, 800, 1000, 1250, 2000, 3150,
         5000, 8000, 10000, 12500, 16000, 20000]
N = 1 << 17


def biquad(kind, fs=48000, **p):
    return dict(engine='biquad', kind=kind, fs=fs, p=p,
                af=f'{kind}=' + ':'.join(f'{k}={v}' for k, v in p.items()))


def other(engine, af, fs=48000, sine=False, **p):
    return dict(engine=engine, fs=fs, p=p, af=af, sine=sine)


CASES = [
    biquad('equalizer', f=1000, t='q', w=1, g=9),
    biquad('equalizer', f=3000, t='o', w=2, g=-12),
    biquad('equalizer', f=300, t='h', w=100, g=6, fs=96000),
    biquad('equalizer', f=300, t='k', w=0.2, g=6, m=0.5),
    biquad('bass', f=100, t='q', w=0.5, g=12),
    biquad('bass', f=100, t='q', w=2, g=12),
    biquad('bass', f=100, t='s', w=0.7, g=-9),
    biquad('bass', f=200, t='q', w=0.5, g=8, p=1),
    biquad('bass', f=100, t='q', w=0.5, g=12, a='zdf'),
    biquad('treble', f=8000, t='q', w=0.5, g=12, fs=44100),
    biquad('treble', f=3000, t='q', w=1, g=-8, p=1),
    biquad('treble', f=3000, t='q', w=1, g=8, b=1024),
    biquad('lowshelf', f=250, t='q', w=0.7, g=6),
    biquad('lowshelf', f=250, t='q', w=0.7, g=6, n=1),
    biquad('highshelf', f=4000, t='o', w=1.5, g=-10),
    biquad('tiltshelf', f=1000, t='q', w=0.5, g=6),
    biquad('tiltshelf', f=1000, t='q', w=0.5, g=6, p=1),
    biquad('lowpass', f=2000, t='q', w=0.707),
    biquad('lowpass', f=2000, t='q', w=4),
    biquad('lowpass', f=500, p=1),
    biquad('highpass', f=120, t='q', w=0.707),
    biquad('highpass', f=120, p=1),
    biquad('bandpass', f=1000, t='q', w=2),
    biquad('bandpass', f=1000, t='h', w=500, csg=1),
    biquad('bandreject', f=1000, t='q', w=0.5),
    biquad('bandreject', f=60, t='h', w=20, m=0.7),
    other('cut', 'asubcut=cutoff=60:order=10', high=True, cutoff=60, order=10),
    other('cut', 'asubcut=cutoff=80:order=5', high=True, cutoff=80, order=5),
    other('cut', 'asupercut=cutoff=20000:order=7', fs=96000, high=False,
          cutoff=20000, order=7),
    other('band', 'asuperpass=centerf=1000:order=4:qfactor=1', stop=False,
          center=1000, order=4, q=1),
    other('band', 'asuperpass=centerf=3000:order=8:qfactor=3', stop=False,
          center=3000, order=8, q=3),
    other('band', 'asuperstop=centerf=1000:order=6:qfactor=1', stop=True,
          center=1000, order=6, q=1),
    other('crossfeed', 'crossfeed=strength=0.2:range=0.5', strength=0.2,
          range=0.5),
    other('crossfeed', 'crossfeed=strength=0.9:range=0.1', strength=0.9,
          range=0.1),
    other('crystalizer', 'crystalizer=i=2:c=0', i=2),
    other('crystalizer', 'crystalizer=i=-4:c=0', i=-4),
    other('superequalizer', 'superequalizer=9b=4:10b=0.5:1b=2',
          gains=[2, 1, 1, 1, 1, 1, 1, 1, 4, .5, 1, 1, 1, 1, 1, 1, 1, 1]),
    other('anequalizer', 'anequalizer=c0 f=1000 w=500 g=9 t=0', f=1000, w=500,
          g=9, t=0),
    other('anequalizer', 'anequalizer=c0 f=2000 w=1500 g=-12 t=1', f=2000,
          w=1500, g=-12, t=1),
    other('anequalizer', 'anequalizer=c0 f=500 w=400 g=4 t=2', f=500, w=400,
          g=4, t=2),
    other('tilt', 'atilt=freq=1000:slope=0.5:width=5000:order=5', freq=1000,
          slope=0.5, width=5000, order=5),
    other('subboost', 'asubboost=boost=2:cutoff=100', sine=True, boost=2,
          cutoff=100, slope=0.5, dry=1, wet=1, feedback=0.9, decay=0,
          delay=20),
    other('subboost', 'asubboost=boost=6:cutoff=200:dry=0.5:decay=0.4:delay=10',
          sine=True, boost=6, cutoff=200, slope=0.5, dry=0.5, wet=1,
          feedback=0.9, decay=0.4, delay=10),
] + [
    other('emphasis', f'aemphasis=mode={m}:type={t}', fs=fs, type=t,
          production=m == 'production')
    for t, m, fs in [('col', 'reproduction', 48000),
                     ('emi', 'reproduction', 48000),
                     ('bsi', 'production', 48000),
                     ('riaa', 'reproduction', 96000),
                     ('riaa', 'production', 48000),
                     ('cd', 'reproduction', 44100),
                     ('50fm', 'reproduction', 48000),
                     ('75fm', 'production', 48000),
                     ('50kf', 'reproduction', 48000),
                     ('75kf', 'production', 44100)]
] + [
    other('raw', 'biquad=b0=0.5:b1=0.2:b2=0.1:a0=1.2:a1=-0.4:a2=0.1:m=0.8',
          b=[.5, .2, .1], a=[1.2, -.4, .1], mix=.8),
    other('fir', "firequalizer=gain_entry='entry(100,6);entry(1000,-4);"
          "entry(5000,3)':delay=0.1", entries=[[100, 6], [1000, -4],
                                               [5000, 3]]),
] + [
    # Far over (or under) its threshold: the filter holds its full range.
    other('dynamic', f'adynamicequalizer=threshold={th}:dfrequency=1000'
          f':dqfactor=0.01:tfrequency=1000:tqfactor=1:ratio=30:range={r}'
          f':mode={m}:tftype={t}:attack=1:release=1', sine=True, shape=t,
          amount=r if m.startswith('boost') else -r, q=1, frequency=1000)
    for t, m, r, th in [('bell', 'cutbelow', 6, 100),
                        ('bell', 'boostbelow', 5, 100),
                        ('lowshelf', 'boostbelow', 4, 100),
                        ('highshelf', 'cutbelow', 5, 100)]
]


def run(af, fs, x):
    """x: (frames, 2) through the filter [af]."""
    r = subprocess.run(
        ['ffmpeg', '-v', 'error', '-f', 'f64le', '-ar', str(fs), '-ac', '2',
         '-i', '-', '-af', af, '-ar', str(fs), '-f', 'f64le', '-'],
        input=x.astype('<f8').tobytes(), capture_output=True)
    if r.returncode or not r.stdout:
        raise SystemExit(f'{af}: {r.stderr.decode()}')
    return np.frombuffer(r.stdout, '<f8').reshape(-1, 2)


def db(v):
    return round(max(-150.0, 20 * np.log10(max(v, 1e-12))), 3)


def level(y, f, fs):
    t = np.arange(len(y)) / fs
    return abs(np.sum(y * np.exp(-2j * np.pi * f * t)))


def measure(case):
    fs, af = case['fs'], case['af']
    freqs = [f for f in FREQS if f < fs * 0.45]
    out = {k: v for k, v in case.items() if k != 'sine'}
    out['f'] = freqs
    if case.get('sine'):
        res = []
        for f in freqs:
            # Quiet, so that the filter never holds back, and long enough
            # for its gain to settle; whole periods at the end.
            t = np.arange(fs * 8) / fs
            x = 1e-3 * np.sin(2 * np.pi * f * t)
            y = run(af, fs, np.stack([x, x], 1))[:, 0]
            res.append(db(level(y[fs * 7:fs * 8], f, fs) /
                          level(x[fs * 7:fs * 8], f, fs)))
        out['db'] = res
        return out
    x = np.zeros((N, 2))
    x[N // 2, 0] = 0.1
    y = run(af, fs, x)
    out['db'] = [db(level(y[:, 0], f, fs) / 0.1) for f in freqs]
    if case['engine'] == 'crossfeed':
        out['cross'] = [db(level(y[:, 1], f, fs) / 0.1) for f in freqs]
    return out


if __name__ == '__main__':
    with ThreadPoolExecutor(6) as pool:
        cases = list(pool.map(measure, CASES))
    version = subprocess.run(['ffmpeg', '-version'], capture_output=True,
                             text=True).stdout.split()[2]
    root = pathlib.Path(__file__).resolve().parents[2]
    path = root / 'test' / 'audio' / 'filter_truth.json'
    path.write_text(
        '{"ffmpeg": "%s", "cases": [\n%s\n]}\n' % (
            version, ',\n'.join(json.dumps(c) for c in cases)))
    print(f'{len(cases)} cases from ffmpeg {version} in {path}')
