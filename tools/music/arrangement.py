"""Phrase-by-phrase orchestration over the project's original sampled note clock."""

from collections import Counter
from math import cos, pi, sin

import instruments as folk
import numpy as np
import sample_bank
from charts import PRELUDES, RIFT_LOOPS, SCORES, chords, pitch_class
from instruments import RATE, hz

WAR = {"23", "24", "25", "26"} | set(RIFT_LOOPS)
GRAND = WAR | {"22", "27", "28", "2a", "2c", "2d", "2f", "32"}
STRINGS = {"violin", "cello", "vln_sp", "vc_sp", "bass", "viola"}
WINDS = {"flute", "oboe", "horn", "horn_sp", "trp", "trp_sp", "tbn"}
BOWED = {"violin": "vln_sp", "cello": "vc_sp", "horn": "horn_sp", "trp": "trp_sp"}
PANS = {
    "violin": -0.61,
    "viola": 0.18,
    "cello": 0.48,
    "bass": 0.05,
    "horn": -0.38,
    "trp": 0.29,
    "tbn": 0.13,
    "flute": 0.24,
    "oboe": -0.19,
    "vln_sp": -0.66,
    "vc_sp": 0.54,
}
SOLO = {"D": "dizi", "E": "erhu", "C": "cello", "X": "xiao", "V": "violin", "P": "pipa", "S": "suona"}


def fit(note, lo, hi):
    while note < lo:
        note += 12
    while note > hi:
        note -= 12
    return note


def near(pc, target):
    return pc + round((target - pc) / 12) * 12


def voice_line(notes, low, high, center):
    """Choose octaves for the whole phrase. Avoid jumps inside a scale or trill."""
    # State is the octave shift. Moving it across a rest is much less costly
    # than breaking the interval between two connected notes.
    cost = {0: 0.0}
    parents = []
    prev = None
    for start, end, note, _ in notes:
        choices = {}
        back = {}
        for shift in range(-48, 49, 12):
            pitch = note + shift
            if not low <= pitch <= high:
                continue

            paths = {}
            for s, previous_cost in cost.items():
                if not prev or shift == s:
                    paths[s] = previous_cost
                    continue
                gap = (start - prev[1]) / RATE
                step = abs(note - prev[2])
                penalty = 1.8 if gap > 0.095 else (4 if step > 6 else 31)
                change = abs(pitch - prev[2] - s)
                paths[s] = previous_cost + penalty + max(0, change - 6) ** 2 * 0.26
            parent = min(paths, key=paths.get)
            weight = min(1.0, (end - start) / (0.21 * RATE))
            choices[shift] = paths[parent] + weight * ((pitch - center) / 10) ** 2
            back[shift] = parent
        cost = choices
        parents.append(back)
        prev = start, end, note
    shift = min(cost, key=cost.get)
    line = []
    for event, options in zip(reversed(notes), reversed(parents)):
        line.append(event[2] + shift)
        shift = options[shift]
    return line[::-1]


class Stage:
    def __init__(self, key, start, end):
        self.k = key
        self.chart = c = SCORES[key]
        self.loud = c.intensity
        self.war = key in WAR
        self.grand = key in GRAND
        self.start, self.end = start, end
        self.rng = np.random.default_rng(5673 + int(key, 16) + int(bool(start)) * 73)
        self.beat = RATE * c.frames / 60.0988
        self.offset = start + round(RATE / 60.0988)
        self.changes = chords(c.changes)
        self.intro = chords(PRELUDES.get(key, "")) if not start else []
        self.upbeat = c.pickup if not start else 0
        self.scale = [pitch_class(c.pentatonic) + i for i in (0, 2, 4, 7, 9)]
        self.tracks = {
            name: np.zeros((end - start + 8 * RATE, 2), "f")
            for name in ("folk", "strings", "winds", "drums")
        }
        self.counts = Counter()

    def cue(self, b):
        if b < 0:
            return ("S" if self.k in ("22", "26") else "V" if self.grand else "X", 0.85)
        bar = min(int(b / 4), len(self.chart.dynamics) - 1)
        level = int(self.chart.dynamics[bar]) * 0.10
        # Turn the short replies over to the other principal on the repeat.
        solos = self.chart.solos
        solo = solos[(bar // 2) % len(solos)]
        if self.start and bar % 4 in (2, 3):
            solo = {"X": "C", "E": "V", "C": "E", "D": "V", "S": "E", "V": "D", "P": "C"}[solo]
        return solo, level + 0.055 * (b % 4) / 4

    def add(self, bus, name, sound, at, gain, pan):
        pos = round(at) - self.start
        src = max(-pos, 0)
        pos = max(pos, 0)
        dest = self.tracks[bus][pos : pos + len(sound) - src]
        if not len(dest) or src >= len(sound):
            return
        x = sound[src : src + len(dest)]
        angle = (1 + pan) * pi / 4
        lr = np.array([cos(angle), sin(angle)], "f") * np.float32(gain)
        if x.ndim == 2:
            dest += x * lr
        else:
            dest[:, 0] += x * lr[0]
            dest[:, 1] += x * lr[1]
        self.counts[name] += 1

    def sample(self, name, pitch, at, dur, gain, pan=None, soft=False):
        if gain < 0.025 or dur < 0.022:
            return
        rng = self.rng
        if name in BOWED and dur < (0.235 if name in STRINGS else 0.192):
            name = BOWED[name]
        if name in STRINGS:
            bus = "strings"
        elif name in WINDS:
            bus = "winds"
        else:
            bus = "drums"
        x = sample_bank.play(name, pitch, dur, soft, rng)
        if bus != "drums":
            advance = 0.032 if name.endswith("_sp") else min(0.052, dur * 0.13)
            at += RATE * (rng.uniform(-0.012, 0.013) - advance)
            gain *= rng.uniform(0.93, 1.04) * min(1, 2 ** ((74 - pitch) / 22))
        self.add(bus, name, x, at, gain, PANS.get(name, 0) if pan is None else pan)

    def chinese(self, name, pitch, at, dur, gain, pan, bend=0):
        if gain < 0.032:
            return
        rng = self.rng
        f = hz(pitch)
        color = 0.54 + 0.36 * self.loud
        if name in ("erhu", "dizi", "xiao"):
            x = folk.sustain(rng, f, dur, 0.19 if name == "xiao" else color, name == "erhu", bend)
        elif name in ("suona", "sheng"):
            x = folk.reed(rng, f, dur, name == "suona")
        elif name in ("yangqin", "bell"):
            x = folk.struck(rng, f, dur, name == "bell")
        else:
            x = folk.pluck(rng, f, dur, color, "bass" if name == "ruan" else name, bend)
        gain *= rng.uniform(0.92, 1.06) * min(1, 2 ** ((73 - pitch) / 24))
        self.add("folk", name, x, at + rng.uniform(0, 0.008) * RATE, gain, pan)

    def melody(self, at, dur, n, strength, solo, dyn, previous, j):
        tune, vln, vc, f = (line[j] for line in self.voices)
        p = tune
        lead = SOLO[solo]
        lyrical = min(1, dur / 0.22)
        g = strength * (0.82 + 0.45 * dyn)
        if self.k == "2c" and dur < 0.071:
            # Palace opening: two alternating notes form a continuous pipa roll.
            # The bowed desks play through the figure instead of retriggering it.
            self.chinese("pipa", n - 12, at, 0.063, g * (0.41 if j % 4 == 0 else 0.30), 0.47)
            if j % 4 == 1:
                self.chinese("zheng", n - 12, at, 0.23, 0.36 * g, -0.52)
            return
        if self.k == "31":
            self.chinese("xiao", n - 12, at, dur, 0.76 * g, 0.03)
            self.chinese("zheng", n - 12, at, dur, 0.37 * g, -0.39)
            if dur > 0.42:
                self.sample("violin", n - 12, at, dur, 0.60 * g, soft=True)
            return
        if self.k == "2e" and n < 52:
            self.sample("vc_sp", n, at, dur, 0.93 * g)
            self.chinese("ruan", n + 12, at, dur, 0.55 * g, -0.26)
            return
        portamento = 0
        if dur > 0.27 and previous and 2 <= abs(n - previous) <= 7 and self.rng.random() < 0.52:
            portamento = np.sign(previous - n) * self.rng.uniform(63, 147)
        if lead in ("dizi", "xiao") or (self.grand and dyn > 0.62 and dur > 0.19):
            flute = lead if lead == "xiao" else "dizi"
            flute_p = f if flute == "dizi" else tune
            weight = 0.96 if lead == flute else 0.36
            self.chinese(flute, flute_p, at, dur, weight * g, 0.10, portamento)
            if dur > 0.175:
                self.sample("flute", flute_p, at, dur, weight * g * 0.43)
        if dur >= 0.085 or lead == "erhu":
            weight = 0.90 if lead == "erhu" else 0.39 if lead in ("cello", "violin", "suona") else 0.26
            self.chinese(
                "erhu", tune, at + 330, dur, weight * g * (0.55 + 0.45 * lyrical), -0.135, portamento
            )
        if lead == "suona" or (self.grand and dyn > 0.88 and dur > 0.28):
            reeds = 0.70 if lead == "suona" else 0.36
            self.chinese("suona", tune, at, dur, g * reeds, 0.04)
            if dur >= 0.134:
                self.sample("oboe", tune, at, dur, g * reeds * 0.51)
            if self.grand and (dur > 0.155 or j % 3 == 0):
                self.sample("trp", fit(p, 58, 78), at, dur, g * 0.32)
        if lead == "pipa" or self.war or dur < 0.18 or dyn > 0.55 or j % 2 == 0:
            pick = p
            pick_gain = (0.87 if lead == "pipa" else 0.53 if self.war or dur < 0.18 else 0.27) * g
            self.chinese("pipa", pick, at, dur, pick_gain, 0.57)
            if dur > 0.41 and (lead == "pipa" or dyn > 0.64 or j % 5 == 0):
                # 琵琶轮指一组五音，重音在大指，长音略渐强。
                gap = 0.066
                for index in range(1, min(16, int((dur - 0.01) / gap))):
                    d = index * gap
                    a = 0.55 + 0.18 * (index % 5 == 0) + 0.14 * d / dur
                    self.chinese("pipa", pick, at + RATE * d, gap, pick_gain * a, 0.60)
        if dur >= 0.07 or lead == "violin" or self.war:
            violin_gain = (
                1.20 if lead == "violin" else (0.45 + 0.35 * dyn if self.grand else 0.29 + 0.29 * dyn)
            )
            self.sample("violin", vln, at, dur, g * violin_gain, soft=(dyn < 0.5))
        if lead == "cello" or (dyn > 0.72 and dur > 0.21) or self.k in ("2f", "31", "32"):
            self.sample("cello", vc, at, dur, g * (1.33 if lead == "cello" else 0.52), 0.29, dyn < 0.49)
        if self.grand and dur > 0.34 and dyn >= 0.59:
            self.sample("horn", fit(vc, 44, 64), at, dur, 0.55 * g, -0.32, dyn < 0.72)

    def answer(self, at, dur, n, g, solo, dyn, j):
        pitch = self.reply[j]
        if self.k == "22" and not self.start and n >= 91:
            self.chinese("dizi", n - 12, at, dur, g * 0.94, 0.19)
        if self.k == "2c" and dur < 0.071:
            self.chinese("yangqin", n - 12, at, 0.095, g * 0.21, -0.49)
            if j % 8 == 0:
                self.sample("violin", n, at, 0.98, g * 0.69, -0.51, True)
                self.chinese("sheng", n - 12, at, 0.97, g * 0.34, -0.20)
            return
        if self.k == "31":
            self.chinese("zheng", n - 12, at, dur, 0.37 * g, 0.45)
            return
        if self.k == "2e" and n < 58:
            self.sample("vln_sp", n + 12, at, dur, 0.50 * g)
            return
        # The second pulse channel is sometimes a short echo, sometimes a
        # complete countermelody. Avoid shadowing all ornaments with strings.
        if dur > 0.095 and (dyn > 0.38 or solo in "VCE"):
            if solo in "EV" or pitch < 57:
                self.sample("cello", self.reply_low[j], at, dur, 0.47 * g, 0.53, dyn < 0.6)
            else:
                self.sample("violin", self.reply_high[j], at, dur, 0.43 * g, 0.35, True)
        if self.k in ("22", "2c", "2f", "32") and dur > 0.46:
            self.chinese("bell", fit(pitch, 55, 73), at, dur, 0.31 * g, -0.33)
        if dur < 0.095 or self.k in ("20", "2b", "2c", "31", "32") and j % 4 in (1, 2):
            self.chinese("yangqin", fit(pitch + 12, 63, 87), at, dur, 0.46 * g, -0.48)
        else:
            bend = self.rng.uniform(42, 83) if dur > 0.39 and j % 3 == 1 else 0
            self.chinese("zheng", pitch, at, dur, (0.53 if not self.war else 0.43) * g, -0.59, bend)
            if dur > 0.52:
                self.chinese("zheng", pitch + 12, at + 0.034 * RATE, dur * 0.61, 0.26 * g, -0.46)

    def bass_line(self, at, dur, n, g, solo, dyn, j):
        if self.k == "31":
            self.chinese("ruan", n - 24, at, dur, g * 0.28, -0.22)
            return
        if n >= 75:
            self.chinese("ruan", fit(n - 12, 46, 73), at, dur, g * 0.48, -0.18)
            return
        vc = fit(n - 12, 36, 58)
        self.chinese("ruan", vc, at, dur, g * (0.51 if self.war else 0.41), -0.20)
        if dur > 0.068 or self.war:
            self.sample("cello", vc, at, dur, g * (0.46 if solo == "C" else 0.72), 0.43, dyn < 0.46)
        if dur > 0.28 or (self.war and j % 2 == 0):
            self.sample("bass", fit(vc - 12, 28, 44), at, max(0.20, dur), 0.67 * g, 0.04)
        if self.grand and dyn > 0.64 and dur > 0.245:
            self.sample("tbn", fit(vc, 39, 57), at, dur * 0.86, 0.34 * g, 0.10)

    def play_score(self, parts):
        register = 66 if self.chart.shift < 0 else 69
        self.voices = [
            voice_line(parts[0], *spec)
            for spec in [(55, 85, register), (55, 90, 74), (36, 69, 54), (61, 92, 77)]
        ]
        self.reply = voice_line(parts[1], 47, 80, 61)
        self.reply_low = voice_line(parts[1], 38, 67, 52)
        self.reply_high = voice_line(parts[1], 55, 87, 67)
        for voice, notes in enumerate(parts[:3]):
            last = None
            tie = 0
            for j, (at, end, n, velocity) in enumerate(notes):
                if at < self.start:
                    if end > self.start and n == notes[-1][2]:
                        tie = end - self.start
                    continue
                if at >= self.end:
                    break
                if j == len(notes) - 1:
                    end += tie
                dur = max(0.032, (end - at) / RATE)
                b = (at - self.offset) / self.beat - self.upbeat
                solo, dyn = self.cue(round(b, 2))
                emphasis = 1.075 if abs(b - 2 * round(b * 0.5)) < 0.04 else 0.968
                g = (velocity / 10) ** 0.81 * emphasis * (0.82 + 0.18 * min(dur / 0.135, 1))
                if voice == 0:
                    self.melody(at, dur, n, g, solo, dyn, last, j)
                elif voice == 1:
                    self.answer(at, dur, n, g, solo, dyn, j)
                else:
                    self.bass_line(at, dur, n, g, solo, dyn, j)
                last = n
        self.orchestrate()
        self.percussion(parts[3])

    def sweep(self, at, descending, amount):
        for i in range(10):
            index = 8 - i if descending else i
            key = 48 + self.scale[index % 5] + (index // 5) * 12
            t = (0.32 if descending else 0.245) * ((10 - i) / 10) ** 1.28
            self.chinese(
                "zheng", key, at - t * RATE, 0.12, (0.14 + 0.024 * i) * amount, -0.72 + 0.075 * i
            )

    def orchestrate(self):
        # Independent lower line and high answer, with different registers
        # from the console's two upper voices. Keep common tones close.
        prev_high, prev_inner, prev_low = 76, 60, 49
        events = [(i * 2 - self.upbeat, c) for i, c in enumerate(self.intro)]
        events += [(i * 2, c) for i, c in enumerate(self.changes)]
        for b, chord in events:
            if self.k == "31" and b >= 6:
                continue
            at = self.offset + (b + self.upbeat) * self.beat
            if at > self.end - 0.06 * RATE or not chord:
                continue
            seconds = min((self.end - at) / RATE, 2 * self.beat / RATE)
            solo, dyn = self.cue(b)
            if b >= 0 and self.k == "2e" and b % 4:
                continue
            if self.k == "2e":
                seconds *= 1.7
            root, fifth = chord[0], chord[-1]
            color = chord[1] if len(chord) > 2 else root
            target = (74, 78, 76, 73)[int(b // 2) % 4]
            high = near((fifth, color, root, fifth)[int(b // 2) % 4], (target + prev_high) * 0.5)
            inner = near(color, 0.4 * prev_inner + 0.6 * 60)
            low = near(root, 0.45 * prev_low + 0.55 * 48)
            prev_high, prev_inner, prev_low = high, inner, low
            g = (0.16 + 0.82 * dyn) * (0.64 + 0.38 * self.loud)
            big = self.grand and (dyn > 0.6 or b < 0)
            # Sheng and violas hold the middle. The top desk moves in replies.
            self.chinese("sheng", inner, at, seconds * 0.93, g * 0.39, -0.29)
            self.sample("viola", fit(near(fifth, 59), 49, 70), at, seconds * 0.98, g * 0.51, 0.19)
            self.sample(
                "violin", high, at, seconds * 0.97, g * (0.68 if solo in "CE" else 0.46), -0.56, True
            )
            if b % 4 == 0 or self.grand or self.k == "30":
                self.sample("cello", low, at, seconds * 0.96, g * 0.72, 0.34, solo in "VDX")
                self.sample("bass", fit(low - 12, 28, 42), at, seconds * 0.95, g * 0.73)
            if self.k == "31":
                continue
            if self.grand or b % 4 == 0:
                self.sample(
                    "horn",
                    near(fifth, 54),
                    at,
                    seconds * 0.89,
                    g * (0.68 if big else 0.37),
                    -0.42,
                    not big,
                )
            if big:
                self.sample("tbn", low, at, seconds * (0.71 if self.war else 0.9), g * 0.48, 0.21)
                self.sample("horn", inner, at + 0.025 * RATE, seconds * 0.87, g * 0.40, -0.11, True)
                if b % 8 == 0 or (b % 4 == 0 and dyn > 0.85):
                    self.sample("trp", near(root, 68), at, seconds * 0.61, 0.38 * g, 0.33)
            if self.k in ("2c", "22", "2f", "32") and (b % 8 == 0 or b < 0 and b % 4 == 0):
                self.chinese("bell", near(root, 64), at, 1.44, 0.56 * g, 0.38)
            if self.k == "22" and b == -4:
                self.sweep(at, False, 1.50)
            if (b > 0 and b % 8 == 0 and (b % 16 == 0 or not self.war)) or (
                self.k in ("2f", "32") and b == 4
            ):
                self.sweep(at, b % 16 == 0, 0.98 + 0.56 * dyn)
            elif b == 0 and self.upbeat >= 1:
                self.sweep(at, False, 1.20)
            if self.war or (big and self.k not in ("2d", "2c")):
                # Rhythmic figures deliberately leave the second half of the bar open.
                for j, off in enumerate((0, 0.75, 1, 1.5) if self.war else (0, 0.5, 1.5)):
                    p = near((root, fifth, color, fifth)[j], 52)
                    amp = (0.71, 0.47, 0.54, 0.42)[j] * g
                    pos = at + off * self.beat
                    if pos >= self.end:
                        break
                    self.sample("vc_sp", p, pos, 0.16, amp, 0.59)
                    if b % 4 or j in (0, 2):
                        self.sample("vln_sp", p + 12, pos, 0.13, amp * 0.79, -0.67)
                    if j in (0, 2):
                        self.chinese("pipa", p + 12, pos, 0.12, amp * 0.59, 0.52)
            else:
                # Broken strings, sometimes picked into the answering wind phrase.
                for j, pc in enumerate((root, fifth, color, fifth)):
                    off = (0, 0.5, 1, 1.5)[j]
                    pos = at + off * self.beat
                    if pos >= self.end or (j == 3 and b % 4):
                        continue
                    pitch = near(pc, (49, 55, 62, 68)[j])
                    self.chinese(
                        "yangqin" if j == 3 else "zheng",
                        pitch,
                        pos,
                        0.29,
                        (0.32 + 0.14 * dyn) * (1 if j == 0 else 0.75),
                        -0.7 + 0.12 * j,
                    )
                    if j in (0, 2) and dyn > 0.45:
                        self.sample("vc_sp", pitch, pos, 0.21, g * 0.44)

    def drum(self, at, gain, pan, deep=False):
        pitch = self.rng.uniform(0.89, 1.07)
        kind = "gu" if deep else "tang"
        self.add("drums", kind, folk.percussion(self.rng, kind, pitch), at, gain * 0.82, pan)
        live = self.rng.choice(["drum", "drum2"] if deep else ["tang1", "tang2"])
        self.sample(live, 0, at + RATE * 0.006, 0.92 if deep else 0.41, gain * 1.22, pan * 0.65)

    def percussion(self, notes):
        # Keep the original accents but replace rapid noise-channel filler with
        # staggered wooden clicks, tuned tanggu strokes and crescendos.
        rng = self.rng
        for j, (at, timbre, vol) in enumerate(notes):
            if not self.start <= at < self.end or vol == 0:
                continue
            b = (at - self.offset) / self.beat - self.upbeat
            _, dyn = self.cue(b)
            if self.k in ("2b", "2e", "2d") and j % 4 != 0:
                continue
            strength = (0.42 + dyn * 0.55) * self.loud * min(1.1, vol / 10)
            pos = at + RATE * rng.uniform(-0.004, 0.004)
            if timbre >= 9 or (self.grand and j % 4 == 0):
                self.drum(pos, strength * 0.88, 0.04, True)
            elif timbre >= 5 or (self.war and j % 2):
                self.drum(pos, strength * 0.74, 0.44 if j % 4 < 2 else -0.39)
            else:
                wood = self.k in ("2b", "2d", "29") or j % 3 == 0
                kind = "clack" if wood else "cymbal"
                self.add(
                    "drums",
                    kind,
                    folk.percussion(rng, kind, rng.uniform(0.9, 1.12)),
                    pos,
                    strength * (0.34 if wood else 0.115),
                    -0.48 if j % 2 else 0.47,
                )
        final = (self.end - self.offset) / self.beat - self.upbeat
        if self.grand:
            for b in list(range(-self.upbeat, 0, 4)) + list(range(0, round(final), 4)):
                if b == -1:
                    continue
                if (self.k == "2f" and b > 8) or (self.k == "32" and b > 4):
                    break
                at = self.offset + (b + self.upbeat) * self.beat
                _, dyn = self.cue(b)
                g = self.loud * (0.56 + 0.56 * dyn)
                strong = (
                    b % 16 == 0 or b == -self.upbeat or (self.k == "2f" and b == 8) or self.k == "32"
                )
                if strong and dyn >= 0.45:
                    self.sample("rumble", 0, at, 2.3, 1.4 * g)
                    self.sample("crash" if dyn > 0.76 else "crash2", 0, at, 2.53, 0.83 * g, -0.27)
                    self.sample(
                        "tam" if dyn > 0.74 else "gong", 0, at + 0.015 * RATE, 3.1, 0.47 * g, 0.23
                    )
                    self.add(
                        "drums",
                        "luo",
                        folk.percussion(rng, "gong", 0.83 if b % 32 else 0.69),
                        at,
                        0.44 * g,
                        0.41,
                    )
                    if at - self.start > 1.3 * RATE:
                        self.sample("rise", 0, at - 0.84 * RATE, 1.9, 0.38 * g, 0.42)
                if dyn > 0.56 or strong:
                    self.drum(at, g * (1.20 if strong else 0.76), -0.05, True)
                if b > 0 and b % 8 == 0 and (self.war or dyn > 0.62):
                    for j in range(8):
                        pos = at - (8 - j) * 0.125 * self.beat + rng.uniform(-0.004, 0.004) * RATE
                        self.drum(pos, g * (0.22 + j * 0.067), (-0.51, 0.48)[j % 2], j == 6)
                if self.war and b % 8 == 4:
                    self.sample("brass", 0, at, 1.55, 0.51 * g, 0.5)
        elif self.k == "30":
            self.sample("gong", 0, self.offset, 3.4, 0.42, -0.28)
        elif self.k in ("20", "21", "29", "2e"):
            for b in range(0, round(final), 8):
                at = self.offset + (b + self.upbeat) * self.beat
                self.drum(at, 0.41 if self.k == "2e" else 0.28, 0.02, True)
