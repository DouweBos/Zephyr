#!/usr/bin/env python3
"""Builds Zephyr Ride's recorded sounds from CC0 Freesound recordings: decodes each source's original (downloaded with a
Freesound sign-in into a folder as <id>.wav, .flac, ...) or, without one, fetches its HQ preview (checking the page still
says CC0), cuts the window, cross-fades it into a seamless loop, normalises its loudness and encodes it.

    python3 -I scripts/ride-sounds.py --originals <originals dir>
    python3 -I scripts/ride-sounds.py <downloads dir>

Needs numpy, ffmpeg and macOS's afconvert. Writes app/Zephyr/Zephyr/Ride/Sounds/ride-*.m4a (the freewheel's clicks as
.caf) and CREDITS.md there.
"""
import json, os, re, subprocess, sys, time, urllib.request
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "app/Zephyr/Zephyr/Ride/Sounds")
RATE = 44100
CC0 = "creativecommons.org/publicdomain/zero/1.0"

# layer, Freesound user/id, window start and length (s), cross-fade (s), RMS target (dBFS), what it is
SOURCES = [
    ("crowd", "kyles/455659", 1.0, 18.0, 1.5, -20, "Crowds at climb tops and sprint lines"),
    ("coast", "JosephSardin/500355", 2.0, 32.0, 2.0, -20, "The sea and gulls on the coast"),
    ("fields", "PuzzleAudio/440807", 2.0, 30.0, 2.0, -24, "Birdsong over the fields"),
    ("woods", "J.Zazvurek/353311", 2.0, 34.0, 2.0, -22, "Birdsong in the woods"),
    ("night", "sengjinn/175020", 2.0, 24.0, 2.0, -24, "Crickets at night"),
    ("leaves", "lunchmoney/378725", 2.5, 30.0, 2.0, -22, "Wind in the trees"),
    ("rain", "jmbphilmes/200273", 2.0, 24.0, 2.0, -22, "Rain"),
    ("pass", "felix.blume/167684", 75.0, 28.0, 2.0, -20, "Wind over the pass"),
    ("gravel", "Garuda1982/524115", 10.0, 24.0, 0.4, -20, "Tyres on gravel"),
    ("cobbles", "kalhan/482723", 165.0, 20.0, 0.4, -20, "Tyres clattering over pavers"),
    ("freewheel", "donkpow/161966", 0.0, 15.0, 0.0, -6, "Freewheel clicks (12 single pawl clicks)"),
]
# Rumble (wind on the microphone, distant traffic) is cut below these at 12 dB an octave; the pass keeps its roar.
HIGH_PASS = {"crowd": 100, "coast": 50, "fields": 150, "woods": 120, "night": 200, "leaves": 120, "rain": 80, "pass": 25,
             "gravel": 50, "cobbles": 40}
# Second recordings mixed under a layer: source, window start (s), level against the main one (dB), what it is. The
# pavers clatter but lack the stones' thump, which the cobble ride carries.
BEDS = {"cobbles": ("gecop/528158", 1.0, -8, "The stones' thump under the clatter")}
# Softens the frame's metal rattle above this (6 dB an octave) so the stones lead.
LOW_PASS = {"cobbles": 6000}
# Limiter knee and ceiling for layers of sharp transients, which AAC would otherwise push over 0 dBFS.
LIMIT = {"cobbles": (0.35, 0.6)}
CLICKS, CLICK_S = 12, 0.03
# AAC bitrate (mono). Below about 96 kbps Apple's encoder cuts the band at 16 kHz, losing the originals' air.
BITRATE = 96000


def get(url, binary=False):
    for _ in range(6):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
            data = urllib.request.urlopen(req, timeout=60).read()
            return data if binary else data.decode("utf-8", "replace")
        except urllib.error.HTTPError as e:
            if e.code != 429:
                raise
            time.sleep(30)
    raise RuntimeError("rate limited: " + url)


def fetch(source, downloads):
    user, sid = source.split("/")
    path, meta_path = os.path.join(downloads, sid + ".mp3"), os.path.join(downloads, sid + ".json")
    if not os.path.exists(meta_path):
        page = get(f"https://freesound.org/people/{user}/sounds/{sid}/")
        licences = set(re.findall(r"creativecommons\.org/[a-z/]+/[0-9.]+", page))
        if licences != {CC0}:
            raise SystemExit(f"{source} is not CC0: {licences}")
        title = re.search(r'data-title="([^"]*)"', page).group(1)
        preview = re.search(r'data-mp3="([^"]*)"', page).group(1).replace("-lq.mp3", "-hq.mp3")
        open(path, "wb").write(get(preview, True))
        json.dump({"title": title, "preview": preview}, open(meta_path, "w"))
        time.sleep(5)
    return path, json.load(open(meta_path))


def original(source, originals):
    """The original's path, and its title from the credits already written (titles need the page, which needs no sign-in)."""
    user, sid = source.split("/")
    paths = [os.path.join(originals, f) for f in os.listdir(originals) if os.path.splitext(f)[0] == sid]
    if len(paths) != 1:
        raise SystemExit(f"want one {sid}.* in {originals}, found {len(paths)}")
    credits = os.path.join(OUT, "CREDITS.md")
    found = re.search(rf"\[([^\]]*)\]\(https://freesound\.org/people/{re.escape(user)}/sounds/{sid}/\)",
                      open(credits).read()) if os.path.exists(credits) else None
    return paths[0], {"title": found.group(1) if found else title(source)}


def title(source):
    user, sid = source.split("/")
    page = get(f"https://freesound.org/people/{user}/sounds/{sid}/")
    return re.search(r'data-title="([^"]*)"', page).group(1)


def decode(path):
    # Originals run to 192 kHz and 24 or 32 bits; folded to mono floats at the app's rate.
    raw = subprocess.run(["ffmpeg", "-loglevel", "error", "-i", path, "-ac", "1", "-ar", str(RATE), "-f", "f32le", "-"],
                         check=True, capture_output=True).stdout
    return np.frombuffer(raw, np.float32).astype(np.float64)


def high_pass(x, hz):
    a = np.exp(-2 * np.pi * hz / RATE)
    y = np.empty_like(x)
    prev_x = prev_y = 0.0
    for i, v in enumerate(x):
        prev_y = a * (prev_y + v - prev_x)
        prev_x = v
        y[i] = prev_y
    return y


def low_pass(x, hz):
    a = np.exp(-2 * np.pi * hz / RATE)
    y = np.empty_like(x)
    prev = 0.0
    for i, v in enumerate(x):
        prev = (1 - a) * v + a * prev
        y[i] = prev
    return y


def rms(x):
    return np.sqrt(np.mean(x ** 2))


def loop(x, start, length, fade):
    """The window [start, start+length) whose head is cross-faded (equal power) with what follows it, so its last sample
    runs on into its first."""
    a, n, f = int(start * RATE), int(length * RATE), int(fade * RATE)
    out = x[a:a + n].copy()
    t = np.linspace(0, np.pi / 2, f)
    out[:f] = x[a:a + f] * np.sin(t) + x[a + n:a + n + f] * np.cos(t)
    return out


def clicks(x, start, length):
    """The loudest isolated pawl clicks: each with 30 ms of quiet after it, cut from just before its peak."""
    seg = x[int(start * RATE):int((start + length) * RATE)]
    edge = np.abs(np.diff(seg, prepend=0))
    ms = RATE // 1000
    env = edge[:len(edge) // ms * ms].reshape(-1, ms).max(1)
    peaks = [i for i in range(40, len(env) - 40) if env[i] == env[i - 30:i + 31].max() and env[i] > np.median(env) * 8]
    peaks = sorted(peaks, key=lambda i: -env[i])[:CLICKS]
    size = int(CLICK_S * RATE)
    fade = np.ones(size)
    fade[-size // 3:] = np.linspace(1, 0, size // 3)
    bank = []
    for p in sorted(peaks):
        c = seg[p * ms - ms:p * ms - ms + size] * fade
        bank.append(c / np.abs(c).max() * 0.5)
    return np.concatenate(bank)


def normalise(x, rms_db, knee=0.89, ceiling=0.99):
    x = x * (10 ** (rms_db / 20) / np.sqrt(np.mean(x ** 2)))
    # A gentle limit for the odd shout or gust.
    over = np.abs(x) > knee
    x[over] = np.sign(x[over]) * (knee + (ceiling - knee) * np.tanh((np.abs(x[over]) - knee) / (ceiling - knee)))
    return x


def write(name, x, compressed):
    wav = os.path.join(OUT, name + ".wav")
    pcm = (np.clip(x, -1, 1) * 32767).astype("<i2").tobytes()
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-f", "s16le", "-ar", str(RATE), "-ac", "1", "-i", "-", wav],
                   input=pcm, check=True)
    if compressed:
        subprocess.run(["afconvert", wav, os.path.join(OUT, name + ".m4a"), "-f", "m4af", "-d", "aac", "-b", str(BITRATE),
                        "-q", "127"], check=True)
    else:
        subprocess.run(["afconvert", wav, os.path.join(OUT, name + ".caf"), "-f", "caff", "-d", "LEI16"], check=True)
    os.remove(wav)


def main():
    args = sys.argv[1:]
    originals = args[args.index("--originals") + 1] if "--originals" in args else None
    downloads = None if originals else args[0]
    fetch_ = (lambda source, _: original(source, originals)) if originals else fetch
    os.makedirs(OUT, exist_ok=True)
    made_from = ("each recording's original (WAV or FLAC, 44.1 to 192 kHz)" if originals else
                 "each recording's HQ preview (128 kbps MP3), Freesound serving originals only after sign-in")
    credits = ["# Zephyr Ride's recorded sounds", "",
               "Field recordings from [Freesound](https://freesound.org), each dedicated to the public domain under "
               "[CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). Cut, looped and normalised by "
               f"`scripts/ride-sounds.py` from {made_from}, and encoded as {BITRATE // 1000} kbps AAC; credited here though "
               "CC0 asks for none.", "",
               "| File | What | Source | Author | Licence |", "| --- | --- | --- | --- | --- |"]
    for layer, source, start, length, fade, rms_db, what in SOURCES:
        path, meta = fetch_(source, downloads)
        x = decode(path)
        if layer == "freewheel":
            write("ride-" + layer, clicks(x, start, length), compressed=False)
            file = "ride-freewheel.caf"
        else:
            x = high_pass(high_pass(x, HIGH_PASS[layer]), HIGH_PASS[layer])
            if layer in LOW_PASS:
                x = low_pass(x, LOW_PASS[layer])
            out = loop(x, start, length, fade)
            if layer in BEDS:
                bed_source, bed_start, bed_db, _ = BEDS[layer]
                bed = decode(fetch_(bed_source, downloads)[0])
                bed = loop(high_pass(high_pass(bed, HIGH_PASS[layer]), HIGH_PASS[layer]), bed_start, length, fade)
                out = out + bed * (rms(out) / rms(bed) * 10 ** (bed_db / 20))
            write("ride-" + layer, normalise(out, rms_db, *LIMIT.get(layer, (0.89, 0.99))), compressed=True)
            file = f"ride-{layer}.m4a"
        for credited, about in [(source, what)] + ([(BEDS[layer][0], BEDS[layer][3])] if layer in BEDS else []):
            user, sid = credited.split("/")
            title = fetch_(credited, downloads)[1]["title"]
            credits.append(f"| `{file}` | {about} | [{title}](https://freesound.org/people/{user}/sounds/{sid}/) | "
                           f"{user} | CC0 1.0 |")
        print(layer, "done")
    open(os.path.join(OUT, "CREDITS.md"), "w").write("\n".join(credits) + "\n")


if __name__ == "__main__":
    main()
