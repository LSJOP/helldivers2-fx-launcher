"""Assemble the three original Sound takes and independent synthesized gestures.
Run with Python 3.9+ and an explicit empty destination. Never loads game audio.
"""
from array import array
import argparse
import hashlib
import math
from pathlib import Path
import random
import wave

RATE = 48000
NAMES = "startup sidebar card click toggle_on toggle_off launch success failure update".split()
LENGTHS_MS = {
    "command":    [1530, 148, 205, 115, 238, 215, 1530, 412, 462, 675],
    "hologram":   [1320, 129, 173, 100, 201, 185, 1320, 362, 418, 614],
    "mechanical": [1610, 165, 233, 128, 262, 252, 1650, 445, 490, 725],
}
# Full private source reels are kept out of the repository and the app.
SOURCE = {
    "command": "80aab61128284b02bfbad094d5fb77ce376040d6a0e0190fe8585eba4abdad81",
    "hologram": "df26bcbd083823dde40d33cc611a0190926703ea80600d6ebe8a8c8ccf74eab8",
    "mechanical": "98cf7694e59b987d1245547cdf508ea2b10447dd31357eef92fbaebceb987b7f",
}
# Source offsets and lengths in milliseconds, independently trimmed at the onset.
CUTS = {
    "command": [(36, 180), (294, 113), (489, 249), (1960, 89), (3682, 106),
                (6035, 111), (6147, 212), (9024, 156), (9202, 207)],
    "hologram": [(206, 170), (385, 305), (2939, 192), (3690, 205), (5190, 1390),
                 (6520, 410), (8170, 191), (8382, 254), (10218, 522)],
    "mechanical": [(226, 706), (2980, 117), (3118, 160), (3644, 166), (6033, 124),
                   (6193, 141), (6759, 142), (9030, 122), (9163, 132), (9750, 182)],
}


def read_reel(source, theme):
    path, = (source / theme).glob("*.wav")
    if hashlib.sha256(path.read_bytes()).hexdigest() != SOURCE[theme]:
        raise ValueError("Unexpected source reel for " + theme)
    with wave.open(str(path)) as wav:
        if wav.getparams()[:3] != (2, 2, RATE):
            raise ValueError("Expected stereo PCM16 at 48 kHz")
        data = array("h", wav.readframes(wav.getnframes()))
    return [(l + r) / 65536 for l, r in zip(data[::2], data[1::2])]


def render(theme, event, reel):
    frames = LENGTHS_MS[theme][event] * 48
    out = [0.] * frames
    rng = random.Random(theme + NAMES[event])
    def mix(ms, samples, level):
        start = round(ms * 48)
        samples = samples[:frames - start]
        gain = level / max(map(abs, samples))
        for i, x in enumerate(samples):
            out[start + i] += gain * x

    def hit(ms, index, level):
        start, length = CUTS[theme][index]
        chunk = reel[start*48:(start+length)*48]
        peak = max(map(abs, chunk))
        onset = next(i for i, n in enumerate(chunk) if abs(n) > peak * .055)
        chunk = chunk[max(0, onset - 60):]
        for i in range(len(chunk)):
            chunk[i] *= min(1., i / 60, (len(chunk)-1-i) / 380) ** 2
        mix(ms, chunk, level)

    def osc(ms, length, low, high, level, attack=2.4, decay=4.4, fm=0.):
        v = []
        phase = 0.
        for i in range(round(length*48)):
            t = i / (length*48)
            phase += 2 * math.pi * (low + (high-low) * (1-(1-t)**2)) / RATE
            env = min(1., i/(attack*48), (1-t)*6) * math.exp(-decay*t)
            v.append(math.sin(phase + fm*math.sin(2.37*phase)*math.exp(-8*t)) * env)
        mix(ms, v, level)

    def air(ms, length, level, cutoff, attack, decay):
        # Damped filtered friction, with an independently seeded pressure envelope.
        x = y = 0.
        v = []
        for i in range(round(length*48)):
            t = i / (length*48)
            x += (rng.uniform(-1.,1.)-x)*min(.96,cutoff*(1.-.5*t))
            y += (x-y)*.046
            v.append((x-y) * min(1., i/(attack*48), (1-t)*5) * math.exp(-decay*t))
        mix(ms, v, level)

    def latch(ms, level, body):
        air(ms, 17, level*.55, .42, .38, 5.2)
        osc(ms+1, 73, body*1.3, body, level, .74, 6, .78)
        osc(ms+3, 50, body*3.6, body*3.3, level*.32, .52, 5)
        osc(ms+5, 63, body*6.12, body*6.12, level*.19, .63, 6)

    if theme == "command":
        if event == 0:
            hit(0,0,.50); latch(62,.44,210); osc(48,1040,83,172,.35,219,1.5)
            air(130,780,.16,.065,183,2.6); hit(350,1,.79); osc(352,510,172,86,.6)
            osc(779,365,468,478,.22,19); hit(968,2,.19); osc(956,558,707,707,.22,14,3)
        elif event == 1:
            hit(0,3,.56); osc(4,138,284,352,.59); osc(18,114,658,655,.22)
        elif event == 2:
            latch(0,.56,315); air(3,116,.27,.16,22,2); hit(59,4,.53); osc(65,137,604,572,.22)
        elif event == 3:
            hit(0,4,.76); osc(0,112,271,183,.69,1.2,5,.4)
        elif event == 4:
            hit(0,5,.65); latch(37,.38,251); osc(48,187,543,735,.4,6,3)
        elif event == 5:
            latch(0,.48,203); osc(2,163,516,246,.42,3,2.7); hit(68,1,.57)
        elif event == 6:
            hit(0,7,.68); latch(132,.55,188); hit(255,6,.7); osc(254,855,122,61,.75,11)
            air(280,940,.28,.13,310,1.75); osc(336,685,199,461,.26,209,2.1,.68)
            latch(876,.64,192); osc(886,625,220,136,.48,21,3.9); osc(910,373,723,704,.16)
        elif event == 7:
            hit(0,3,.62); osc(0,212,394,421,.5); osc(104,302,688,690,.43,8,3.5)
        elif event == 8:
            hit(0,8,.61); osc(5,188,303,202,.5,4,3,.77); osc(161,291,207,142,.53,7,3,.58)
        else:
            hit(0,6,.5); osc(68,207,330,368,.25); latch(191,.39,208)
            osc(239,426,593,592,.31,14,3.2); osc(250,322,886,884,.13,18)
    elif theme == "hologram":
        if event == 0:
            hit(0,0,.61); osc(26,633,322,648,.16,217,1.8)
            air(109,803,.16,.16,362,1.2); hit(423,5,.47)
            osc(699,516,837,841,.29,11,3); osc(723,588,1258,1252,.09,8,4)
        elif event == 1:
            osc(0,120,1020,489,.61,2,5,.9); hit(9,2,.18)
        elif event == 2:
            hit(0,2,.29); osc(1,95,470,923,.41); osc(46,124,977,768,.33,4,3)
        elif event == 3:
            hit(0,3,.39); osc(0,92,782,592,.61,1.3,6,.38)
        elif event == 4:
            osc(0,107,411,689,.44); hit(38,6,.26); osc(53,144,856,1094,.31)
        elif event == 5:
            hit(0,0,.35); osc(4,177,789,328,.47,5,3,.49)
        elif event == 6:
            hit(0,3,.55); hit(48,4,.29); osc(33,503,202,95,.48,13,4)
            for n in range(5):
                osc(158+n*76,129,399+92*n,519+123*n,.14,5,4,.28)
            air(330,699,.28,.2,297,1.6); hit(714,5,.41)
            osc(811,501,690,441,.37,7,3.7); osc(822,368,265,192,.33,21)
        elif event == 7:
            hit(0,6,.42); osc(74,233,655,855,.27); hit(107,7,.48)
        elif event == 8:
            hit(0,2,.34); osc(6,190,643,438,.41,4,3,.65)
            air(83,194,.19,.25,14,2); osc(126,280,434,331,.36,4,4,.4)
        else:
            osc(0,221,305,598,.33,12); hit(60,8,.46); osc(236,366,958,954,.17,22,3.7)
    else:
        if event == 0:
            hit(0,0,.66); osc(17,453,135,67,.51,5)
            air(320,802,.27,.125,235,1.7); hit(585,4,.54); hit(679,5,.48)
            air(766,411,.31,.25,37,2); latch(1050,.58,138); hit(1082,6,.42)
            osc(1080,511,103,97,.27,7,4)
        elif event == 1:
            hit(0,1,.81); latch(32,.46,317); air(51,112,.15,.18,5,4)
        elif event == 2:
            air(0,169,.33,.2,15,2.8); hit(13,3,.31); hit(84,2,.74); latch(91,.38,185)
        elif event == 3:
            latch(0,.55,216); hit(7,6,.52); air(40,78,.2,.34,4,5)
        elif event == 4:
            hit(0,7,.72); air(36,112,.17,.16,11,3); hit(111,8,.55); latch(118,.39,297)
        elif event == 5:
            hit(0,5,.4); latch(57,.64,140); hit(120,9,.57); osc(64,171,145,86,.34)
        elif event == 6:
            latch(0,.62,160); hit(49,1,.46); hit(189,2,.41)
            air(205,601,.36,.16,17,2.7); osc(225,586,91,151,.33,89,2,.68)
            hit(601,0,.53); air(665,635,.28,.28,71,2); hit(1146,8,.47)
            latch(1194,.79,137); osc(1198,443,131,62,.47,6,4)
        elif event == 7:
            hit(0,4,.61); hit(88,5,.49); latch(173,.55,303)
            osc(183,250,378,365,.21,1.7,4,.23); air(188,185,.2,.23,16,3)
        elif event == 8:
            hit(0,3,.55); latch(59,.52,151); air(93,165,.24,.1,7,2)
            hit(213,7,.56); osc(216,268,173,89,.46,3,4,1.35)
        else:
            hit(0,1,.58); hit(76,2,.45); air(101,319,.27,.19,26,2)
            hit(363,4,.62); hit(477,5,.5); latch(493,.57,214); osc(500,215,199,193,.28)

    # DC rejection and gentle high-end rolloff. Match perceived level using
    # a high-passed detector, short RMS windows and a bounded soft peak.
    dc = lp = hp = 0.
    power = []
    for i, x in enumerate(out):
        dc += .006 * (x - dc)
        lp += .56 * (x - dc - lp)
        out[i] = lp
        hp += .024 * (lp - hp)
        power.append((lp - .82 * hp) ** 2)
    ms = [sum(power[i:i+960])/960 for i in range(0,frames,960)]
    active = [p for p in ms if p > max(ms)*.002]
    loud = math.sqrt(.63 * sum(active)/len(active) + .37 * max(ms))
    target = [.112,.081,.085,.073,.087,.085,.128,.099,.098,.106][event]
    vol = min(target/loud, 1.25 / max(map(abs, out)))
    def sample(i, x):
        fade = min(1., i/42, (frames-1-i)/353)
        return round(25900 * math.tanh(x*vol/.79) * fade)
    return array("h",(sample(i,x) for i,x in enumerate(out)))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("takes", type=Path)
    parser.add_argument("dest", type=Path)
    args = parser.parse_args()
    args.dest.mkdir(parents=True,exist_ok=False)
    for name in LENGTHS_MS:
        reel = read_reel(args.takes, name)
        directory = args.dest / name
        directory.mkdir()
        for event, key in enumerate(NAMES):
            with wave.open(str(directory / (key+".wav")), "wb") as file:
                file.setparams((1,2,RATE,0,"NONE",""))
                file.writeframes(render(name, event, reel).tobytes())


if __name__ == "__main__":
    main()
