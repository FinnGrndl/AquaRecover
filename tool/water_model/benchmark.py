"""Scores colour restoration on simulated dives with known true colours.

`make` needs the `air` folder from fetch.py. It writes pictures under water to
`bench/in`, the originals to `bench/true`, and results of published classical
methods to `bench/<method>`. `score` compares folders with the originals.

The water uses the per-metre transmission of Jerlov's ocean and coastal types,
as given by Li et al. (UWCNN, 2020). It is independent of the ranges train.py
draws from, but it is still a simulation, not a dive.
"""
import sys
from pathlib import Path

import cv2
import numpy as np

WATER = {  # red, green, blue transmission per metre, and how often it is drawn
    "I": ((.805, .961, .982), 2), "IB": ((.83, .95, .968), 3),
    "II": ((.80, .925, .94), 4), "III": ((.75, .885, .89), 3),
    "1C": ((.75, .885, .875), 3), "3C": ((.71, .82, .80), 3),
    "5C": ((.67, .73, .67), 1.5), "7C": ((.62, .61, .50), .5),
}
OCEAN = ("I", "IB", "II", "III")
LUMA = np.array([.2126, .7152, .0722])


def to_linear(v):
    return np.where(v <= .04045, v / 12.92, ((v + .055) / 1.055) ** 2.4)


def to_srgb(v):
    return np.where(v <= .0031308, v * 12.92, 1.055 * np.clip(v, 1e-9, None) ** (1 / 2.4) - .055)


def read(path):
    return cv2.imread(str(path))[..., ::-1] / 255.0


def write(path, picture):
    path.parent.mkdir(parents=True, exist_ok=True)
    cv2.imwrite(str(path), np.clip(picture * 255 + .5, 0, 255).astype(np.uint8)[..., ::-1])


def submerge(air, seed):
    rng = np.random.default_rng(seed)
    scene = to_linear(air)
    if scene.mean() < .3:
        scene = scene * min(1.6, .32 / max(np.percentile(scene.mean(2), 60), 1e-3))
    scene = np.clip(scene, 0, 1)
    h, w = scene.shape[:2]
    odds = np.array([share for _, share in WATER.values()])
    kind = rng.choice(list(WATER), p=odds / odds.sum())
    per_metre = np.array(WATER[kind][0])
    depth = rng.uniform(2, 22) if kind in OCEAN else rng.uniform(1.5, 9)
    near, far = rng.uniform(.6, 2.5), rng.uniform(1, 7)
    bumps = cv2.resize(rng.normal(size=(5, 5)), (w, h), interpolation=cv2.INTER_CUBIC)
    height = np.linspace(1, 0, h)[:, None] * np.ones((1, w))
    distance = np.clip(near + far * height ** 1.5 + bumps * .35 * near, .3, None)
    if rng.random() < .45:  # open water behind the subject
        wave = cv2.resize(rng.normal(size=(1, 9)), (w, 1), interpolation=cv2.INTER_CUBIC)
        edge = h * rng.uniform(.15, .4) + wave * h * .05
        distance = distance + 60 / (1 + np.exp(-(edge - np.arange(h)[:, None]) / 3))
    sunlight = per_metre ** depth
    through = per_metre ** (distance[..., None] * 1.25)
    attenuation = -np.log(per_metre)
    glow = sunlight * np.array([.35, .75, 1.]) ** .5 * .715 * attenuation.min() / attenuation
    picture = scene * sunlight * through + glow * rng.uniform(.7, 1.2) * (1 - through)
    mean = picture.reshape(-1, 3).mean(0)
    balance = np.clip(mean.max() / mean, 1, rng.uniform(1.2, 2.2))
    picture = picture * balance ** rng.uniform(.2, .9)
    picture = picture * rng.uniform(.17, .30) / (picture @ LUMA).mean()
    picture = picture + rng.normal(size=picture.shape) * np.sqrt(np.clip(picture, 0, 1) * 2e-4 + 1e-5)
    visible = through[..., 1] * np.exp(-np.maximum(distance - 15, 0))
    return to_srgb(np.clip(picture, 0, 1)), to_srgb(scene), visible


def grey_world(v):
    mean = v.reshape(-1, 3).mean(0)
    return np.clip(v * mean.mean() / np.maximum(mean, 1e-3), 0, 1)


def channel_stretch(v):
    low, high = np.percentile(v, .5, axis=(0, 1)), np.percentile(v, 99.5, axis=(0, 1))
    return np.clip((v - low) / np.maximum(high - low, 1e-3), 0, 1)


def fusion(v):
    """Ancuti et al., Color Balance and Fusion for Underwater Image Enhancement, 2018."""
    mean = v.reshape(-1, 3).mean(0)
    r, g, b = v[..., 0], v[..., 1], v[..., 2]
    r = r + (mean[1] - mean[0]) * (1 - r) * g
    if mean[2] < mean[1] * .8:
        b = b + (mean[1] - mean[2]) * (1 - b) * g
    balanced = grey_world(np.clip(np.dstack([r, g, b]), 0, 1))
    inputs = [balanced ** 1.6, np.clip(2 * balanced - cv2.GaussianBlur(balanced, (0, 0), 3), 0, 1)]

    def weight(x):
        lab = cv2.cvtColor(np.float32(x), cv2.COLOR_RGB2LAB)
        contrast = np.abs(cv2.Laplacian(lab[..., 0] / 100, cv2.CV_32F))
        soft = cv2.cvtColor(cv2.GaussianBlur(np.float32(x), (5, 5), 0), cv2.COLOR_RGB2LAB)
        saliency = np.linalg.norm(soft - lab.reshape(-1, 3).mean(0), axis=2) / 100
        saturation = np.sqrt(((x - x.mean(2, keepdims=True)) ** 2).mean(2))
        return contrast + saliency + saturation + .1

    def shrink(x):
        levels = [np.float32(x)]
        for _ in range(4):
            levels.append(cv2.pyrDown(levels[-1]))
        return levels

    def grow(x, like):
        return cv2.pyrUp(x, dstsize=like.shape[1::-1])

    weights = [weight(x) for x in inputs]
    total = sum(weights)
    blended = [0] * 5
    for x, w in zip(inputs, weights):
        levels = shrink(x)
        details = [a - grow(b, a) for a, b in zip(levels, levels[1:])] + [levels[-1]]
        for i, (share, detail) in enumerate(zip(shrink(w / total), details)):
            blended[i] = blended[i] + share[..., None] * detail
    out = blended[-1]
    for level in reversed(blended[:-1]):
        out = grow(out, level) + level
    return np.clip(out, 0, 1)


def dark_channel(v):
    """Drews et al., Transmission Estimation in Underwater Single Images, 2013."""
    patch = np.ones((15, 15))
    dark = cv2.erode(np.float32(v[..., 1:].min(2)), patch)
    glow = v.reshape(-1, 3)[np.argsort(dark.ravel())[-max(1, dark.size // 1000):]].mean(0)
    through = 1 - .95 * cv2.erode(np.float32((v[..., 1:] / np.maximum(glow[1:], .05)).min(2)), patch)
    through = np.maximum(cv2.GaussianBlur(through, (0, 0), 12), .15)
    return grey_world(np.clip((v - glow) / through[..., None] + glow, 0, 1))


METHODS = {
    "grey_world": grey_world,
    "channel_stretch": channel_stretch,
    "fusion": fusion,
    "dark_channel": dark_channel,
}


def make(work):
    bench = work / "bench"
    for i, path in enumerate(sorted((work / "air").glob("*.png"))):
        picture, truth, visible = submerge(read(path), 1000 + i)
        name = f"{i:03d}.png"
        write(bench / "in" / name, picture)
        write(bench / "true" / name, truth)
        write(bench / "visible" / name, visible[..., None].repeat(3, 2))
        picture = read(bench / "in" / name)
        for method, restore in METHODS.items():
            write(bench / method / name, restore(picture))


def to_lab(v):
    return cv2.cvtColor(np.float32(v), cv2.COLOR_RGB2LAB)


def ciede2000(one, two):
    l1, a1, b1 = one.T.astype(float)
    l2, a2, b2 = two.T.astype(float)
    mean_c = (np.hypot(a1, b1) + np.hypot(a2, b2)) / 2
    g = .5 * (1 - np.sqrt(mean_c ** 7 / (mean_c ** 7 + 25. ** 7)))
    a1, a2 = a1 * (1 + g), a2 * (1 + g)
    c1, c2 = np.hypot(a1, b1), np.hypot(a2, b2)
    h1, h2 = np.degrees(np.arctan2(b1, a1)) % 360, np.degrees(np.arctan2(b2, a2)) % 360
    turn = np.where(c1 * c2 == 0, 0, (h2 - h1 + 180) % 360 - 180)
    dh = 2 * np.sqrt(c1 * c2) * np.sin(np.radians(turn / 2))
    l, c = (l1 + l2) / 2, (c1 + c2) / 2
    h = np.where(np.abs(h1 - h2) > 180, h1 + h2 + 360, h1 + h2) / 2
    t = (1 - .17 * np.cos(np.radians(h - 30)) + .24 * np.cos(np.radians(2 * h))
         + .32 * np.cos(np.radians(3 * h + 6)) - .2 * np.cos(np.radians(4 * h - 63)))
    sl = 1 + .015 * (l - 50) ** 2 / np.sqrt(20 + (l - 50) ** 2)
    x, y = (c2 - c1) / (1 + .045 * c), dh / (1 + .015 * c * t)
    turn = -np.sin(np.radians(60 * np.exp(-((h - 275) / 25) ** 2))) * 2 * np.sqrt(c ** 7 / (c ** 7 + 25. ** 7))
    return np.sqrt(((l2 - l1) / sl) ** 2 + x * x + y * y + turn * x * y)


def score(work, folders):
    """Lower is better. Only pixels the water did not swallow count."""
    bench = work / "bench"
    print(f"{'':20}{'CIEDE2000':>10}{'colour':>8}{'cast on greys':>15}")
    for folder in folders:
        rows = []
        for path in sorted((bench / "true").glob("*.png")):
            subject = read(bench / "visible" / path.name)[::2, ::2, 0] > .25
            if subject.sum() < 500:
                continue
            truth = read(path)[::2, ::2][subject]
            result = to_linear(read(Path(folder) / path.name)[::2, ::2][subject])
            # Exposure is a matter of taste, so it is matched first.
            gain = np.median(to_linear(truth) @ LUMA) / max(np.median(result @ LUMA), 1e-4)
            a, b = to_lab(to_srgb(np.clip(result * gain, 0, 1))[None])[0], to_lab(truth[None])[0]
            grey = (np.hypot(b[:, 1], b[:, 2]) < 6) & (b[:, 0] > 20)
            cast = np.hypot(a[grey, 1], a[grey, 2]).mean() if grey.sum() > 200 else np.nan
            rows.append((ciede2000(a, b).mean(), np.hypot(*(a - b)[:, 1:].T).mean(), cast))
        total, colour, cast = np.nanmean(rows, 0)
        print(f"{Path(folder).name:20}{total:10.2f}{colour:8.2f}{cast:15.2f}")


if __name__ == "__main__":
    command, root, *rest = sys.argv[1:]
    if command == "make":
        make(Path(root))
    else:
        score(Path(root), rest)
