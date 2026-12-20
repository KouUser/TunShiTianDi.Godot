"""Concert pitch and phrase cues for the campaign and the three time-rift battles."""

from dataclasses import dataclass


# Each pair of chords is a four-beat bar. A dot repeats a chord, "5" is an
# open fifth and "s" a suspended fourth. The last cell can end mid-measure.
# Solo cues, every eight beats: D dizi, X xiao, E erhu, P pipa, S suona,
# V first violins and C cellos. Dynamics are marked by four-beat bar.
@dataclass(frozen=True)
class Score:
    frames: int
    pickup: int
    shift: int
    pentatonic: str
    intensity: float
    solos: str
    dynamics: str
    changes: str


# FC2 battle cues use one Ogg each. The sample offsets are the original
# loop points. Keep the intro and the repeating 64 beats separate.
RIFT_LOOPS = {"03": 256410, "05": 294740, "06": 352248}

SCORES = {
    "03": Score(
        20, 16, 0, "Ab", 0.78, "CVCVPEVC", "6768778977787789",
        "Eo . . D5 Eo . . D5 Eo . . D5 Eo . . F5 "
        "Db Eb Fm . Db Eb Fm . Db Eb Fm . Db Eb C5 .",
    ),
    "05": Score(
        23, 16, 0, "Db", 0.92, "CVPECEVC", "8789778978898899",
        "Bbm Ab Ebm F5 " * 3 + "Bb5 Ab5 Ebm F5 "
        "Gb Ab Bbm . Gb Ab Bb5 Gb5 Gb Ab Bbm . Gb Ab Bbm .",
    ),
    "06": Score(
        22, 20, 0, "Gb", 1.0, "VCVCECVC", "9889789988998999",
        "Ebm . Db5 . B . Db5 Bb5 " * 2
        + "B . Db . Ebm Db5 C5 . B . Db . Ebm . . .",
    ),
    "20": Score(
        32,
        1,
        -12,
        "Eb",
        0.30,
        "DPEXCVEVD",
        "43565534445667875",
        "Ab Bb Cm . Ab Bb Cm . Ab Bb Eb D5 Db Gs Cm . C . Eb . Fm . Bb . Em A5 Eb . Fm . Gm . Ab Bb",
    ),
    "21": Score(
        40,
        0,
        -12,
        "Ab",
        0.34,
        "XCEVCVEV",
        "222344545667884",
        "F5 . Fm . Fm Db F5 Ab Db Eb Fm . Db Eb Ab . D5 Eb Ab . Db Eb Fm . Db Eb F5 . F5",
    ),
    "22": Score(
        28,
        16,
        -12,
        "C",
        1,
        "SVCEDSVS",
        "8779987597678989",
        "Am . A5 . D5 . A5 . Am . A5 . D5 . A5 . C . Am . C . Am . D5 . C . B5 . E5 .",
    ),
    "23": Score(
        24,
        4,
        0,
        "Bb",
        0.87,
        "PSEVCDSVS",
        "89566785456878987",
        "D . Gm . G5 . G5 . Gm . C5 . C5 . C5 . C5 . G5 F5 F5 . C5 Bb5 C5 Bb5 D5 . Eb . F . G5 .",
    ),
    "24": Score(
        28,
        4,
        -12,
        "F",
        0.96,
        "SVEPCSDVS",
        "97586798657669899",
        "Dm . Dm . Gm . D5 A5 Dm . D5 . C5 G5 Dm C5 Bb Gm C . Bb Gm C A G5 . A5 . Bb D5 Dm Ab5 A5",
    ),
    "25": Score(
        24,
        8,
        0,
        "G",
        1,
        "CESVPCSS",
        "8769986789689999",
        "Em . Em . D . Em . Em . Em . D . Em . F . G . F . G . Ab5 B5 Am . Bb5 . B5 .",
    ),
    "26": Score(
        28,
        4,
        -12,
        "Gb",
        1,
        "SVPECDSS",
        "9987699867698899",
        "Eb5 . Ebm . Ebm . Ebm . Ab5 . Abm . Abm . Abm . Bb5 . Ab . Gb . F . Db . C . B . Bb .",
    ),
    "27": Score(
        28,
        1,
        -12,
        "Ab",
        0.72,
        "DVECDVSE",
        "6578687845766889",
        "Ab Eb Ab . Db Ab Bbm Eb Db Eb Fm Db Ab Eb Ab . Gb . Db . Ebm . Db . B . Bbm . Ab . Db Eb",
    ),
    "28": Score(
        32,
        4,
        0,
        "E",
        0.86,
        "CVDESEVSC",
        "667867695478675899",
        "C#m . C#m . C#m . C#m . B . B . A . G#m . C#m . C# . C# . B . C# . B . E . F#5 . A . B G#",
    ),
    "29": Score(
        28,
        0,
        -12,
        "Gb",
        0.36,
        "XEDCVEVCDV",
        "33454655426756456865",
        "Ebm Bbm Gb Db Ab5 Ebm Db . Ab5 Ebm Gb Db Ebm Bbm Eb5 . "
        "Ab5 Ebm Ebs Ebm Ab5 Ebm Eb5 . Ab5 Ebm Ebs Ebm Ab5 Ebm Eb5 . "
        "Ab5 Eb5 Gb Db Db Ab5 Ebm .",
    ),
    "2a": Score(
        32,
        0,
        -12,
        "G",
        0.82,
        "SEVCPDSES",
        "87696578965767989",
        "G . G . Em . Em . Am Bm Em G C B Em B5 E . C . C . Em . E5 . C . C . D5 . D5 .",
    ),
    "2b": Score(32, 0, -12, "G", 0.22, "PDVE", "43564575", "G . G . G . G . C . D . C . D ."),
    "2c": Score(
        32,
        16,
        -12,
        "Db",
        0.64,
        "DSEVCS",
        "778665876799",
        "Ab . Ebm Bb5 Ab . Bb5 . Ab . Ebm Bb5 Gb Ab Bb5 . Bbm Ab Gb Ebm Gb Ab Bb5 .",
    ),
    "2d": Score(
        32,
        0,
        0,
        "Ab",
        0.67,
        "CXEVEDCVVSEVDCSEVEVS",
        "2345566845656789567767884576899967899998",
        "Ab5 . Ab . Ab . Ab . B5 . B . B . Eb . " + "Ab . Ab . Ab5 . Ab . Ab . E . Ab5 . A5 . "
        "B . Eb . Db . Eb . E . Ab . Gb . Eb5 . " * 2,
    ),
    "2e": Score(
        28,
        8,
        -12,
        "Gb",
        0.46,
        "CXPVECXECXPVEDCEXVCXPEVC",
        "323445663345656733457687345665784356543434567787",
        "Ebm . Ab5 . Ebm . D5 . " * 2
        + "Abm . Db5 . Abm . G5 . " * 2
        + "E . Eb5 . Db5 . B . E . Eb5 . Db5 . D5 . "
        + "Abm . Db5 . Abm . G5 . " * 2
        + "Ebm . Ab5 . Ebm . D5 . " * 2
        + "B . Bb5 . Ab5 . Gb . B . Bb5 . Ab5 . A5 .",
    ),
    "2f": Score(24, 0, 0, "F", 1, "SV", "7899", "F Dm Bb C F ."),
    "30": Score(28, 0, -12, "Ab", 0.38, "CEV", "66654", "Fm G5 Fm G5 Db Gb C5 C Fm"),
    "31": Score(20, 0, -12, "Eb", 0.12, "X", "342", "Cm Bb Cm ."),
    "32": Score(20, 0, 0, "C", 0.94, "S", "699", "C G C ."),
}

# Preludes do not recur in the looping section.
PRELUDES = {
    "03": "D5 . . . F5 Db5 F5 .",
    "05": "F5 Gb5 Bb5 Gb5 Gb5 . Ab .",
    "06": "D5 C5 Eb5 Db5 C5 Bb5 B5 . Db5 .",
    "22": "D G C#m A5 A E5 Es Am",
    "23": "Gm .",
    "24": "A .",
    "25": "B5 . B .",
    "26": "Eb5 .",
    "28": "A B",
    "2c": "Bb5 . Bbm . Gb F5 Eb Bbm",
    "2e": "Ebm - Ebm Db5",
}


def pitch_class(name):
    return "C D EF G A B".index(name[0]) + int("#" in name) - int("b" in name)


def chords(text):
    out = []
    for name in text.split():
        if name == ".":
            out.append(out[-1])
        elif name == "-":
            out.append(())
        else:
            root = pitch_class(name)
            steps = {"m": (0, 3, 7), "5": (0, 7), "s": (0, 5, 7), "o": (0, 3, 6)}.get(
                name[-1], (0, 4, 7)
            )
            out.append(tuple((root + interval) % 12 for interval in steps))
    return out
