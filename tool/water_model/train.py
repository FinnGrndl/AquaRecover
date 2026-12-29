"""Trains the water colour model on simulated dives. See README.md."""
import math
import sys
import time
from pathlib import Path

import numpy as np
import torch
from torch import nn

SIDE = 96
FEATURES, HIDDEN, CODE = 38, 48, 32
LUMA = torch.tensor([0.2126, 0.7152, 0.0722])
XYZ = torch.tensor([
    [0.4124, 0.3576, 0.1805],
    [0.2126, 0.7152, 0.0722],
    [0.0193, 0.1192, 0.9505],
])
WHITE = torch.tensor([0.9505, 1.0, 1.089])


def to_linear(v):
    return torch.where(v <= .04045, v / 12.92, ((v.clamp(min=.04) + .055) / 1.055) ** 2.4)


def to_srgb(v):
    return torch.where(v <= .0031308, v * 12.92, 1.055 * v.clamp(min=.0031308) ** (1 / 2.4) - .055)


def to_lab(v):
    x = to_linear(v) @ XYZ.T / WHITE
    f = torch.where(x > .008856, x.clamp(min=.008856) ** (1 / 3), 7.787 * x + 16 / 116)
    return torch.stack([
        116 * f[..., 1] - 16,
        500 * (f[..., 0] - f[..., 1]),
        200 * (f[..., 1] - f[..., 2]),
    ], -1)


def uniform(n, low, high):
    return low + (high - low) * torch.rand(n)


def cloud(n, cells):
    return nn.functional.interpolate(
        torch.randn(n, 1, cells, cells), (SIDE, SIDE), mode="bicubic", align_corners=False
    )[:, 0]


def dive(air, n):
    """Returns camera pictures, true colours, and how visible each pixel is."""
    b1 = (slice(None), None, None)  # one value per scene
    b3 = (slice(None), None, None, None)
    scene = air[torch.randint(len(air), (n,))]
    mirrored = torch.rand(n) < .5
    scene[mirrored] = scene[mirrored].flip(2)
    scene = to_linear(scene)
    # Wrecks, sand, and black-and-white pictures: colour is not always there.
    pale = torch.where(torch.rand(n) < .15, uniform(n, 0, .35), torch.ones(n))[b3]
    grey = (scene @ LUMA)[..., None]
    scene = grey + (scene - grey) * pale
    light = (scene @ LUMA).flatten(1).mean(1)
    scene = (scene * (uniform(n, .8, 1.25) * (.22 / light.clamp(min=.08)).clamp(.7, 1.8))[b3]).clamp(0, 1)

    # Attenuation per metre, from clear blue ocean to green coastal water.
    green = torch.rand(n) ** 1.3
    attenuation = torch.stack([
        uniform(n, .18, .30) + green * .18,
        .035 + green * .30 * uniform(n, .7, 1.3),
        .018 + green * .33 * uniform(n, .7, 1.5),
    ], -1)
    depth = uniform(n, 0, 1) ** 1.2 * (20 - 14 * green)
    near = uniform(n, .3, 2.6)
    far = uniform(n, 0, 14) * torch.rand(n) ** 1.5
    height = torch.linspace(1, 0, SIDE)[None, :, None]
    distance = near[b1] + far[b1] * height ** 1.5
    distance = (distance + cloud(n, 5) * (.35 * near)[b1] + cloud(n, 14) * (.12 * near)[b1]).clamp(min=.15)
    # Open water behind the subject in about half of the scenes.
    edge = SIDE * uniform(n, .1, .95)[:, None] + nn.functional.interpolate(
        torch.randn(n, 1, 8), SIDE, mode="linear")[:, 0] * 6
    behind = torch.sigmoid(edge[:, None, :] - torch.arange(SIDE)[None, :, None])
    distance = distance + behind * 60 * (torch.rand(n) < .55).float()[b1]
    # Some pictures never went under water and should stay as they are.
    dry = torch.rand(n) < .12
    distance[dry] *= .02
    depth[dry] = 0

    sunlight = torch.exp(-attenuation * depth[:, None])
    torch_beam = (torch.rand(n) < .2).float()[b1] * torch.sigmoid((cloud(n, 4) - .6) * 4)
    torch_beam = torch_beam * uniform(n, .3, 1.5)[b1] * torch.exp(-distance / 3)
    through = torch.exp(-attenuation[:, None, None] * distance[..., None] * uniform(n, .9, 1.5)[b3])
    glow = sunlight * (attenuation.min(1)[0][:, None] / attenuation) ** uniform(n, .4, 1.1)[:, None]
    glow = glow * uniform(n, .45, 1.0)[:, None] * torch.exp(.15 * torch.randn(n, 3))
    picture = scene * (sunlight[:, None, None] + torch_beam[..., None]) * through + glow[:, None, None] * (1 - through)

    # The camera: partial white balance, exposure, noise, and a tone curve.
    mean = picture.mean((1, 2))
    balance = torch.minimum(mean.max(1)[0][:, None] / mean, uniform(n, 1, 2.6)[:, None]) ** uniform(n, 0, 1)[:, None]
    picture = picture * balance[:, None, None]
    picture = picture * ((uniform(n, 0, 1) ** 1.4 * .42 + .08) / (picture @ LUMA).mean((1, 2)))[b3]
    picture = picture + torch.randn_like(picture) * torch.sqrt(
        picture.clamp(0, 1) * uniform(n, .5, 4)[b3] * 1e-4 + 1e-5)
    picture = to_srgb(picture.clamp(0, 1))
    picture = picture + uniform(n, -.05, .25)[b3] * (picture - .5) * (1 - (2 * picture - 1) ** 2) * .9
    luma = (picture @ LUMA)[..., None]
    picture = (luma + (picture - luma) * uniform(n, .85, 1.3)[b3]).clamp(0, 1)
    picture = (picture * 255).round() / 255

    # The goal: neutral light and clearer water that still looks like water.
    visible = through.max(-1, True)[0]
    clearer = visible ** .55
    hue = .45 * glow / glow.max(1)[0][:, None] + .55 * torch.tensor([.04, .50, .88])
    water = hue / (hue @ LUMA)[:, None] * ((glow * balance) @ LUMA).clamp(.05, .22)[:, None]
    goal = to_srgb((scene * clearer + water[:, None, None] * (1 - clearer)).clamp(0, 1))
    return picture, goal, visible[..., 0]


def features(picture):
    """The same numbers as `WaterSceneSamples.features` in Dart."""
    x = picture[:, ::3, ::3].reshape(len(picture), -1, 3)
    percentiles = torch.quantile(x, torch.tensor([.01, .1, .25, .5, .75, .9, .99]), dim=1)
    strongest = x.max(-1)[0].clamp(min=1 / 255)
    deficit = ((strongest - x[..., 0]) / strongest).clamp(0, 1)
    starved = (deficit ** 4 + 1e-4)[..., None]
    intact = ((1 - deficit) ** 4 + 1e-4)[..., None]
    centred = x - x.mean(1, True)
    covariance = centred.transpose(1, 2) @ centred / x.shape[1] * 10
    return torch.cat([
        percentiles.permute(1, 0, 2).flatten(1),
        x.mean(1),
        (x * starved).sum(1) / starved.sum(1),
        (x * intact).sum(1) / intact.sum(1),
        deficit.mean(1, True),
        (deficit ** 4).mean(1, True),
        torch.stack([covariance[:, a, b] for a, b in
                     ((0, 0), (1, 1), (2, 2), (0, 1), (0, 2), (1, 2))], 1),
    ], 1)


class WaterColourModel(nn.Module):
    def __init__(self):
        super().__init__()
        self.e1 = nn.Linear(FEATURES, HIDDEN)
        self.e2 = nn.Linear(HIDDEN, CODE)
        self.p1 = nn.Linear(3 + CODE, HIDDEN)
        self.p2 = nn.Linear(HIDDEN, HIDDEN)
        self.p3 = nn.Linear(HIDDEN, 3)
        nn.init.zeros_(self.p3.weight)
        nn.init.zeros_(self.p3.bias)
        self.register_buffer("mu", torch.zeros(FEATURES))
        self.register_buffer("sd", torch.ones(FEATURES))

    def forward(self, colours, scene):
        code = torch.tanh(self.e2(torch.tanh(self.e1((scene - self.mu) / self.sd))))
        code = code[:, None].expand(-1, colours.shape[1], -1)
        h = torch.tanh(self.p1(torch.cat([colours * 4 - 2, code], -1)))
        h = h + torch.tanh(self.p2(h))
        return torch.sigmoid(torch.logit(colours, .004) + self.p3(h))


def loss(result, goal, visible):
    a, b = to_lab(result), to_lab(goal)
    chroma = torch.hypot(b[..., 1], b[..., 2])
    difference = (a - b) * torch.tensor([.6, 1., 1.]) / (1 + .018 * chroma)[..., None]
    distance = torch.sqrt((difference ** 2).sum(-1) + 1)
    subject = (visible > .25).float()
    weight = .45 + .55 * subject
    # Without this term the model plays safe and answers with greyish colours.
    result_chroma = torch.sqrt(a[..., 1] ** 2 + a[..., 2] ** 2 + .01)
    missing = ((result_chroma - chroma) * subject).sum(1) / subject.sum(1).clamp(min=20)
    return (distance * weight).sum() / weight.sum() + torch.sqrt(missing ** 2 + 1).mean()


def main(work, minutes):
    torch.manual_seed(1)
    air = torch.tensor(np.load(work / "air.npy")).float() / 255
    model = WaterColourModel()
    scene = features(dive(air, 400)[0])
    model.mu[:] = scene.mean(0)
    model.sd[:] = scene.std(0) + 1e-3
    optimizer = torch.optim.Adam(model.parameters())
    start, step, running = time.time(), 0, 0.0
    while (progress := (time.time() - start) / 60 / minutes) < 1:
        rate = 4e-3 * min(1, step / 100) * .5 * (1 + math.cos(math.pi * progress)) + 2e-5
        for group in optimizer.param_groups:
            group["lr"] = rate
        with torch.no_grad():
            picture, goal, visible = dive(air, 48)
            scene = features(picture)
            pick = torch.randint(SIDE * SIDE, (48, 500))[..., None]
            colours = picture.flatten(1, 2).gather(1, pick.expand(-1, -1, 3))
            goals = goal.flatten(1, 2).gather(1, pick.expand(-1, -1, 3))
            seen = visible.flatten(1).gather(1, pick[..., 0])
        value = loss(model(colours, scene), goals, seen)
        optimizer.zero_grad()
        value.backward()
        nn.utils.clip_grad_norm_(model.parameters(), 1.0)
        optimizer.step()
        step += 1
        running = value.item() if step == 1 else .98 * running + .02 * value.item()
        if step % 500 == 0:
            print(step, f"{running:.3f}", f"{progress:.0%}", flush=True)
            torch.save(model.state_dict(), work / "partial.pt")
    torch.save(model.state_dict(), work / "model.pt")


if __name__ == "__main__":
    main(Path(sys.argv[1]), float(sys.argv[2]) if len(sys.argv) > 2 else 30)
