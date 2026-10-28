#!/usr/bin/env python3
"""Builds Forest's bundled sound packs from Creative Commons recordings on freesound.org.

Each source is a long recording of someone typing or clicking. This script finds clean keystrokes in it
(a press followed by its quieter release, with quiet around both), cuts several takes of each, and writes
them as Mechvibes v2 packs into Packs/, plus CREDITS.md.

Requires ffmpeg and numpy. Downloads are cached in tools/.cache/raw.

    python3 tools/build_packs.py            # build every pack
    python3 tools/build_packs.py mx-brown   # rebuild one pack and print what it found
"""
from __future__ import annotations

import json
import subprocess
import sys
import urllib.request
import wave
from dataclasses import dataclass, field
from pathlib import Path

import numpy as np
from numpy.lib.stride_tricks import sliding_window_view

ROOT = Path(__file__).resolve().parent.parent
CACHE = ROOT / "tools" / ".cache" / "raw"
SR = 48_000
MS = SR // 1000


@dataclass(frozen=True)
class Source:
    """A freesound recording and what to cut from it."""

    sound_id: int
    preview: str  # "<id>_<user id>", the name of the public high-quality preview on freesound's CDN
    title: str
    author: str
    license: str
    role: str = "keys"  # "keys": presses and releases; "heavy": only Space-like keys; "clicks": mouse presses

    @property
    def url(self) -> str:
        return f"https://freesound.org/s/{self.sound_id}/"


@dataclass(frozen=True)
class Tuning:
    """Per-pack calibration knobs; every recording's room, mic and typist differ."""

    attack_db: float = 10.0     # how sharply a transient must rise above the last 25 ms to count as a keystroke
    min_release_gap: int = 50   # ms between a press and its release; also the shortest press take
    max_release_gap: int = 220
    heavy_share: float = 0.15   # fraction of presses considered Space-like when there is no dedicated heavy source
    min_centroid: float = 0.0   # Hz; drops duller transients from click sources that also contain other sounds
    filter: str = ""            # extra ffmpeg filter applied to every take, e.g. "lowpass=f=2500"
    gain_db: float = 0.0        # offset from the shared loudness target


@dataclass(frozen=True)
class Pack:
    id: str
    kind: str  # "Keyboard" or "Mouse"
    name: str
    subtitle: str
    sources: tuple[Source, ...]
    tuning: Tuning = field(default_factory=Tuning)


HAKO = Source(546167, "546167_12206738", "Keyboard Typing 10 (WhiteFox, Mechanical)", "grcekh", "CC0")
MX_BROWN = Source(400167, "400167_7690632", "Mechanical Keyboard Cherry MX Brown", "majod", "CC0")
LEOPOLD = Source(450282, "450282_9373288", "Mechanical Keyboard Typing (Treble Version)", "stu556", "CC0")
BLUE = Source(744991, "744991_15865291", "keyboard-typing-blue-switches", "aalorv", "CC BY 4.0")
SPACEBAR = Source(515810, "515810_11083177", "Pressing spacebar on computer mechanical keyboard.wav",
                  "felipe31moreno", "CC BY 3.0", role="heavy")
MX_BLUE = Source(638035, "638035_2278166", "Mechanical Keyboard Typing Cherry Blue Switches", "simeonradivoev", "CC0")
MX_RED = Source(499773, "499773_3236898", "Keyboard clicking typing Cherry Red Mechanical", "handygaber", "CC0")
TYPEWRITER = Source(801121, "801121_17238913", "Typewriter Typing 04", "nvmbky", "CC0")
BORNHOLM = Source(75105, "75105_649468", "Old typewriter.wav", "juskiddink", "CC BY 4.0")
MOUSE_CLICK = Source(730938, "730938_15857333", "Mouse Click", "SoundBiterSFX", "CC0", role="clicks")
OFFICE_MOUSE = Source(843786, "843786_15096086", "Computer Mouse Clicks & Space Bar Press – Raw Mechanical Sound",
                      "ManDaKi", "CC0", role="clicks")
LIGHT_MOUSE = Source(787883, "787883_16873716", "Mouse click sound", "StevenTDZ", "CC0", role="clicks")

PACKS = [
    Pack("hako-violet", "Keyboard", "Hako Violet", "Tactile", (HAKO,)),
    Pack("mx-brown", "Keyboard", "MX Brown", "Deep tactile", (MX_BROWN,)),
    Pack("leopold", "Keyboard", "Leopold", "Bright tactile", (LEOPOLD,)),
    Pack("blue", "Keyboard", "Blue", "Clicky", (BLUE, SPACEBAR)),
    Pack("mx-blue", "Keyboard", "MX Blue", "Light clicky", (MX_BLUE, SPACEBAR)),
    Pack("mx-red", "Keyboard", "MX Red", "Linear", (MX_RED,)),
    Pack("typewriter", "Keyboard", "Typewriter", "Vintage", (TYPEWRITER,)),
    Pack("bornholm", "Keyboard", "Bornholm", "1912 typewriter", (BORNHOLM,)),
    Pack("snap", "Mouse", "Snap", "Loud and sharp", (MOUSE_CLICK,), Tuning(gain_db=2)),
    Pack("soft", "Mouse", "Soft", "Light and muted", (MOUSE_CLICK,),
         Tuning(filter="lowpass=f=2200", gain_db=-6)),
    Pack("office", "Mouse", "Office", "Classic", (OFFICE_MOUSE,), Tuning(min_centroid=4500)),
    Pack("feather", "Mouse", "Feather", "Quiet", (LIGHT_MOUSE,), Tuning(gain_db=-8)),
]

PRESS_TAKES, RELEASE_TAKES, HEAVY_TAKES = 6, 4, 3
# Median peak per take group after normalising: packs match in loudness, releases are softer, heavy keys fuller.
TARGET_PEAK_DB = {"press": -4.0, "release": -14.0, "heavy": -2.0, "heavy-release": -12.0}
CEILING_DB = -0.5


@dataclass
class Stroke:
    """A clean keystroke: press onset, release onset and the end of usable audio after the release (ms)."""

    press: int
    release: int
    end: int
    level: float
    release_level: float
    centroid: float = 0.0
    clean: float = 0.0


def fetch(source: Source) -> Path:
    path = CACHE / f"{source.sound_id}.mp3"
    if not path.exists():
        CACHE.mkdir(parents=True, exist_ok=True)
        folder = source.sound_id // 1000
        url = f"https://cdn.freesound.org/previews/{folder}/{source.preview}-hq.mp3"
        request = urllib.request.Request(url, headers={"User-Agent": "Forest pack builder"})
        with urllib.request.urlopen(request, timeout=60) as response:
            path.write_bytes(response.read())
    return path


def decode(path: Path, extra_filter: str = "") -> np.ndarray:
    filters = ",".join(f for f in ("highpass=f=40", extra_filter) if f)
    raw = subprocess.run(
        ["ffmpeg", "-v", "error", "-i", str(path), "-ac", "1", "-ar", str(SR), "-af", filters, "-f", "f32le", "-"],
        capture_output=True, check=True,
    ).stdout
    return np.frombuffer(raw, dtype=np.float32).copy()


def envelope_db(audio: np.ndarray) -> np.ndarray:
    frames = len(audio) // MS
    peaks = np.abs(audio[: frames * MS]).reshape(frames, MS).max(axis=1)
    return 20 * np.log10(peaks + 1e-9)


def transients(env: np.ndarray, tuning: Tuning) -> tuple[np.ndarray, np.ndarray]:
    """Onset times (ms) and peak levels of every sharp transient."""
    floor = np.percentile(env, 10)
    local_max = sliding_window_view(np.pad(env, 15, constant_values=-200.0), 31).max(axis=1)
    recent_min = sliding_window_view(np.pad(env, (25, 0), mode="edge"), 26).min(axis=1)
    candidates = np.where((env >= local_max) & (env - recent_min >= tuning.attack_db) & (env > floor + 15))[0]

    peaks: list[int] = []
    for i in candidates[np.argsort(-env[candidates])]:  # loudest first, so ringing never hides a real hit
        if all(abs(i - p) >= 30 for p in peaks):
            peaks.append(int(i))
    peaks.sort()

    onsets = []
    for p in peaks:
        onset = p
        while onset > max(p - 15, 0) and env[onset - 1] > env[p] - 25:
            onset -= 1
        onsets.append(onset)
    return np.array(onsets, dtype=int), env[np.array(peaks, dtype=int)]


def centroid(audio: np.ndarray, start: int, length_ms: int = 60) -> float:
    chunk = audio[start * MS : (start + length_ms) * MS]
    spectrum = np.abs(np.fft.rfft(chunk * np.hanning(len(chunk))))
    freqs = np.fft.rfftfreq(len(chunk), 1 / SR)
    return float((spectrum * freqs).sum() / (spectrum.sum() + 1e-9))


def find_strokes(audio: np.ndarray, tuning: Tuning) -> list[Stroke]:
    """Press/release pairs. Typing overlaps, so takes are not isolated; each is cut at the next onset instead.

    The release is the loudest transient in the release window that is quieter than the press yet audible.
    Quieter transients before it (stabiliser rattle) stay in the press take; anything nearly as loud as the
    press is the next key and closes the window.
    """
    env = envelope_db(audio)
    onsets, levels = transients(env, tuning)
    strokes = []
    for i in range(len(onsets) - 1):
        press = onsets[i]
        r = None
        for j in range(i + 1, len(onsets)):
            gap = onsets[j] - press
            if gap > tuning.max_release_gap or levels[j] > levels[i] - 3:
                break
            if gap >= tuning.min_release_gap and levels[j] >= levels[i] - 25 and (r is None or levels[j] > levels[r]):
                r = j
        if r is None:
            continue
        release = onsets[r]
        following = onsets[r + 1] if r + 1 < len(onsets) else len(env)
        if following - release < 50:  # the release needs room to sound like more than a tick
            continue
        if env[press + 20 : release - 5].min(initial=0) > levels[i] - 15:  # the press must ring out first
            continue
        end = min(following - 3, release + 140)
        stroke = Stroke(press, release, end, float(levels[i]), float(levels[r]),
                        clean=min(release - press, 150) + min(end - release, 140))
        stroke.centroid = centroid(audio, press)
        strokes.append(stroke)
    return strokes


def find_clicks(audio: np.ndarray, tuning: Tuning) -> list[Stroke]:
    """Button-down clicks. A click is two loud transients, down then up; only the down plays, on press."""
    env = envelope_db(audio)
    onsets, levels = transients(env, tuning)
    loud = levels >= levels.max() - 20  # the rest is handling noise
    clicks = []
    last_loud = -10_000
    for i in np.where(loud)[0]:
        onset = onsets[i]
        is_button_up = onset - last_loud <= 160
        last_loud = onset
        if is_button_up:
            continue
        after = (onsets[i + 1] if i + 1 < len(onsets) else len(env)) - onset
        brightness = centroid(audio, onset, 30)
        if after < 40 or brightness < tuning.min_centroid:
            continue
        end = onset + min(after - 3, 120)
        clicks.append(Stroke(onset, end, end, float(levels[i]), float(levels[i]), brightness, clean=min(after, 120)))
    return clicks


def pick(strokes: list[Stroke], count: int, release: bool = False) -> list[Stroke]:
    """The cleanest takes, those within 3 dB of the median first, so no take jumps out."""
    if len(strokes) < count:
        raise SystemExit(f"only {len(strokes)} clean takes found, need {count}; adjust the pack's Tuning")
    level = (lambda s: s.release_level) if release else (lambda s: s.level)
    median = np.median([level(s) for s in strokes])
    return sorted(strokes, key=lambda s: (abs(level(s) - median) > 3, -s.clean))[:count]


def cut(audio: np.ndarray, start_ms: int, end_ms: int) -> np.ndarray:
    take = audio[max(start_ms - 2, 0) * MS : end_ms * MS].copy()
    fade_in, fade_out = MS // 2, min(15 * MS, len(take) // 3)
    take[:fade_in] *= np.linspace(0, 1, fade_in)
    take[-fade_out:] *= np.linspace(1, 0, fade_out) ** 2
    return take


def write_wav(path: Path, samples: np.ndarray) -> None:
    pcm = (np.clip(samples, -1, 1) * 32767).astype("<i2")
    with wave.open(str(path), "wb") as out:
        out.setnchannels(1)
        out.setsampwidth(2)
        out.setframerate(SR)
        out.writeframes(pcm.tobytes())


def peak_db(samples: np.ndarray) -> float:
    return float(20 * np.log10(np.abs(samples).max() + 1e-9))


def build(pack: Pack) -> None:
    takes: dict[str, list[np.ndarray]] = {"press": [], "release": [], "heavy": [], "heavy-release": []}
    for source in pack.sources:
        audio = decode(fetch(source), pack.tuning.filter)
        if source.role == "clicks":
            clicks = pick(find_clicks(audio, pack.tuning), PRESS_TAKES)
            takes["press"] += [cut(audio, c.press, c.end) for c in clicks]
            print(f"  {source.sound_id}: {len(clicks)} clicks")
            continue

        strokes = find_strokes(audio, pack.tuning)
        if source.role == "heavy":
            heavy, regular = strokes, []
        else:
            # Space bars are a little louder and boomier; the very loudest hits are slams and carriage returns.
            low, high = np.percentile([s.level for s in strokes], [70, 97])
            boomy = sorted((s for s in strokes if low <= s.level <= high), key=lambda s: s.centroid)
            heavy = boomy[: max(int(len(strokes) * pack.tuning.heavy_share), HEAVY_TAKES)]
            regular = [s for s in strokes if s not in heavy]
        print(f"  {source.sound_id}: {len(strokes)} clean strokes ({len(heavy)} heavy candidates)")

        if regular:
            takes["press"] += [cut(audio, s.press, s.release - 3) for s in pick(regular, PRESS_TAKES)]
            takes["release"] += [cut(audio, s.release, s.end) for s in pick(regular, RELEASE_TAKES, release=True)]
        if source.role == "heavy" or not any(s.role == "heavy" for s in pack.sources):
            takes["heavy"] += [cut(audio, s.press, s.release - 3) for s in pick(heavy, HEAVY_TAKES)]
            takes["heavy-release"] += [cut(audio, s.release, s.end) for s in pick(heavy, HEAVY_TAKES, release=True)]

    folder = ROOT / "Packs" / pack.kind / pack.id
    folder.mkdir(parents=True, exist_ok=True)
    for old in folder.glob("*.wav"):
        old.unlink()
    gains = {}
    for group, samples in takes.items():
        if not samples:
            continue
        target = TARGET_PEAK_DB[group] + pack.tuning.gain_db
        peaks = [peak_db(t) for t in samples]
        gain_db = target - float(np.median(peaks))
        gains[group] = gain_db
        for n, (take, peak) in enumerate(zip(samples, peaks), start=1):
            # Keep some natural variation between takes, but no take more than 2 dB off its group's target.
            final_peak = min(float(np.clip(peak + gain_db, target - 2, target + 2)), CEILING_DB)
            write_wav(folder / f"{group}{n}.wav", take * 10 ** ((final_peak - peak) / 20))

    config: dict = {
        "id": f"forest-{pack.id}",
        "name": pack.name,
        "subtitle": pack.subtitle,
        "key_define_type": "multi",
        "version": 2,
        "sound": f"press{{1-{len(takes['press'])}}}.wav",
        "defines": {},
        "credits": [{"title": s.title, "author": s.author, "license": s.license, "url": s.url} for s in pack.sources],
    }
    if takes["release"]:
        config["soundup"] = f"release{{1-{len(takes['release'])}}}.wav"
    if takes["heavy"]:
        for code in (57, 28, 14):  # Space, Return, Backspace in Mechvibes codes
            config["defines"][str(code)] = f"heavy{{1-{len(takes['heavy'])}}}.wav"
            config["defines"][f"{code}-up"] = f"heavy-release{{1-{len(takes['heavy-release'])}}}.wav"
    (folder / "config.json").write_text(json.dumps(config, indent=2, ensure_ascii=False) + "\n")
    counts = ", ".join(f"{len(takes[k])} {k} ({g:+.0f} dB)" for k, g in gains.items())
    print(f"{pack.kind}/{pack.id}: {counts}")


def write_credits() -> None:
    lines = [
        "# Sound credits",
        "",
        "Every sound in `Packs/` was cut from these recordings on [freesound.org](https://freesound.org)",
        "by `tools/build_packs.py`. CC0 recordings are public domain; CC BY recordings require this credit.",
        "",
    ]
    for pack in PACKS:
        lines.append(f"## {pack.name} ({pack.kind.lower()})")
        lines.append("")
        for s in pack.sources:
            lines.append(f"- [{s.title}]({s.url}) by {s.author}, {s.license}")
        lines.append("")
    (ROOT / "CREDITS.md").write_text("\n".join(lines))


def main(selected: list[str]) -> None:
    known = {p.id for p in PACKS}
    unknown = set(selected) - known
    if unknown:
        raise SystemExit(f"unknown pack(s): {', '.join(sorted(unknown))}; choose from {', '.join(sorted(known))}")
    for pack in PACKS:
        if not selected or pack.id in selected:
            build(pack)
    for kind in ("Keyboard", "Mouse"):  # the app lists built-in packs in this order
        order = [p.id for p in PACKS if p.kind == kind]
        (ROOT / "Packs" / kind / "index.json").write_text(json.dumps(order, indent=2) + "\n")
    write_credits()


if __name__ == "__main__":
    main(sys.argv[1:])
