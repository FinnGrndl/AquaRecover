# Water colour model

`WaterColourModel` predicts what a colour looked like before the water changed
it. This folder holds the code that trained its 7,667 weights. The app does not
need any of it.

There are no photos whose true colours are known both above and under water, so
the training makes them: air photos go under water with the usual image
formation model. Light loses colour on its way down (`exp(-a * depth)`) and to
the camera (`exp(-a * distance)`), the water adds its own glow, and the camera
adds partial white balance, exposure, noise, and a tone curve. Attenuation runs
from clear blue ocean to green coastal water.

The training photos come from [Open Images V7](https://storage.googleapis.com/openimages/web/index.html)
and are listed there under CC BY 2.0. They are only read during training. No
photo, and no user data, is part of the app.

```sh
python3 -m venv .venv && .venv/bin/pip install torch numpy pillow opencv-python-headless
.venv/bin/python tool/water_model/fetch.py work     # thumbnails for training and test
.venv/bin/python tool/water_model/train.py work     # about 30 minutes on four CPU cores
.venv/bin/python tool/water_model/export.py work    # writes the Dart and Swift weights
```

`export.py` writes `lib/core/processing/water_colour_weights.dart` and the end
of the four `WaterColourModel.swift` copies. Then update
`test/fixtures/water_colours.json` with
`dart run tool/water_model/update_reference.dart` and run the tests.

`benchmark.py` puts 90 other air photos under water with measured Jerlov water
types, which the training does not use, and scores a folder of results against
the true colours:

```sh
.venv/bin/python tool/water_model/benchmark.py make work
# render work/bench/in with any method into another folder, then
.venv/bin/python tool/water_model/benchmark.py score work <folder>...
```
