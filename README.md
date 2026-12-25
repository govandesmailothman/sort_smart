# SortSmart

A Flutter and Dart demonstration app for on-device image recognition and everyday recycling guidance. SortSmart runs a bundled pretrained image classification model locally in **Google Chrome** (via self-hosted LiteRT.js WebAssembly) as well as on native platforms via `flutter_litert`. Photos, model weights, labels, and inference never leave the device—there is no cloud AI API or remote inference call.

## Run in Google Chrome (Windows / macOS / Linux)

1. Ensure Flutter (`>=3.10.0`, tested with Flutter `3.47.8` / Dart `3.13.7`) and Google Chrome are installed.
2. From this folder, install dependencies:

   ```powershell
   flutter pub get
   ```

3. Launch in Chrome:

   ```powershell
   flutter run -d chrome
   ```

4. Or build a production web bundle (`build/web`) with all model assets and self-hosted LiteRT.js WASM files included (use `--no-web-resources-cdn` to also bundle CanvasKit locally for completely offline hosting):

   ```powershell
   flutter build web --no-web-resources-cdn
   ```

## Run on Android or iOS

`flutter_litert` also bundles native LiteRT runtimes for Android (`minSdk` 24+) and iOS (`15.0+`). Connect a device or start an emulator/simulator and run `flutter run`.

## Bundled local AI assets & runtime

- **Model**: `assets/models/efficientnet_lite0.tflite` (MediaPipe `EfficientNet-lite image classifier` v1.0.0, float32, Apache-2.0 license).
  - Input tensor: `[1, 224, 224, 3]` `float32`, RGB channel order, normalized with `(pixel - 127.0) / 128.0` (`[-0.9921875, 1.0]`).
  - Output tensor: `[1, 1000]` `float32` probabilities.
- **Labels**: `assets/models/labels.txt` (`labels_without_background.txt`, 1,000 ImageNet classes, 0-indexed, extracted directly from the model's embedded TFLite metadata).
- **Web Runtime**: Self-hosted `@litertjs/core@2.6.0` and `@litertjs/wasm-utils@2.6.0` ESM + WASM binaries in `web/litertjs/` (Apache-2.0 license), configured via `configureLiteRtWebLoader` so the built web app makes no runtime CDN requests.

## Demo flow

1. Click the photo card in Chrome and choose an item image from your computer (JPEG, PNG, WebP, GIF, or BMP).
2. Observe the on-device loading/recognition state.
3. Review the detected object label, confidence percentage, and cautious sorting suggestion.
4. Try everyday items such as a water bottle, carton/paper, can, glass bottle/jar, and fruit.
5. Note that the model recognizes object categories rather than material composition; SortSmart presents cautious guidance and reminds users that local recycling rules vary.
