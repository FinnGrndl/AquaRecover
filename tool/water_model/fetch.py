"""Downloads thumbnails of air photos from Open Images V7 (CC BY 2.0)."""
import concurrent.futures
import csv
import io
import random
import sys
import urllib.request
from pathlib import Path

import numpy as np
from PIL import Image, ImageOps

LABELS = "https://storage.googleapis.com/openimages/v7/"
PHOTO = "https://open-images-dataset.s3.amazonaws.com/validation/{}.jpg"
WANTED = {
    "Beach", "Rock", "Flower", "Food", "Sand", "Reptile", "Bird", "Market",
    "Garden", "Vegetable", "Fruit", "Portrait", "Toy", "Tree", "Animal",
    "Fish", "Clothing", "Street", "Statue", "Insect",
}
UNWANTED = {
    "Water", "Night", "Black-and-white", "Monochrome", "Underwater", "Sea",
    "Aquarium", "Fisheye lens", "Underwater diving", "Scuba diving",
    "Coral reef", "Marine biology",
}
TEST_PHOTOS = 90
TRAINING_PHOTOS = 2600


def read_csv(name):
    with urllib.request.urlopen(LABELS + name) as response:
        yield from csv.reader(io.TextIOWrapper(response, "utf-8"))


def candidates():
    names = {row[0]: row[1] for row in read_csv("oidv7-class-descriptions.csv")}
    labels = {}
    rows = read_csv("oidv7-val-annotations-human-imagelabels.csv")
    next(rows)
    for image, _, label, confidence in rows:
        if float(confidence) > 0:
            labels.setdefault(image, set()).add(names.get(label))
    chosen = sorted(
        image for image, found in labels.items()
        if found & WANTED and not found & UNWANTED
    )
    random.Random(7).shuffle(chosen)
    return chosen


def photo(image):
    try:
        with urllib.request.urlopen(PHOTO.format(image), timeout=20) as response:
            return image, Image.open(io.BytesIO(response.read())).convert("RGB")
    except OSError:
        return image, None


def main(work):
    (work / "air").mkdir(parents=True, exist_ok=True)
    chosen = candidates()
    training = []
    with concurrent.futures.ThreadPoolExecutor(16) as pool:
        for image, picture in pool.map(photo, chosen[:TEST_PHOTOS]):
            if picture:
                picture.thumbnail((480, 480), Image.LANCZOS)
                picture.save(work / "air" / f"{image}.png")
        rest = chosen[TEST_PHOTOS:TEST_PHOTOS + TRAINING_PHOTOS]
        for _, picture in pool.map(photo, rest):
            if picture:
                small = np.asarray(ImageOps.fit(picture, (96, 96), Image.BOX))
                # Nearly grey photos teach nothing about colour.
                if (small.max(2).astype(int) - small.min(2)).mean() > 12:
                    training.append(small)
    np.save(work / "air.npy", np.stack(training))
    print(len(training), "training photos")


if __name__ == "__main__":
    main(Path(sys.argv[1]))
