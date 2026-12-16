"""Measure the response of the exact FFmpeg filter graphs used by SoundPreset."""
from array import array
from math import log10, sqrt
from pathlib import Path
import re
import subprocess
import sys

source = (Path(__file__).resolve().parents[1] / "Sources/MediaCore/Viewing.swift").read_text()
filters = dict(re.findall(r'case \.(\w+): "lavfi=\[(.*?)\]"', source))
assert set(filters) == {"dialogue", "night"}


def rms(frequency, graph):
    result = subprocess.check_output([
        "ffmpeg", "-nostdin", "-v", "error", "-f", "lavfi", "-i",
        f"sine=frequency={frequency}:duration=2:sample_rate=48000",
        "-af", graph or "anull", "-f", "f32le", "-",
    ])
    samples = array("f", result)
    if sys.byteorder != "little":
        samples.byteswap()
    samples = samples[48000:]
    assert len(samples) == 48000 and max(map(abs, samples)) < 1
    return sqrt(sum(value * value for value in samples) / len(samples))


gains = {}
for frequency in (90, 2400):
    baseline = rms(frequency, None)
    for name, graph in filters.items():
        gains[name, frequency] = change = 20 * log10(rms(frequency, graph) / baseline)
        print(f"{name} at {frequency} Hz: {change:+.2f} dB relative to Original")

assert 2.5 < gains["dialogue", 2400] - gains["dialogue", 90] < 3.5
assert -12.5 < gains["night", 90] < -11.5
assert -6.5 < gains["night", 2400] < -5.5
