import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart' show AssetBundle, rootBundle;
import 'package:flutter_litert/flutter_litert.dart';
import 'package:image/image.dart' as img;

import 'litert_web_config_stub.dart'
    if (dart.library.js_interop) 'litert_web_config_web.dart';
import 'sorting_advice.dart';

/// Exception thrown when an image file cannot be decoded or is unsupported.
class UnsupportedImageException implements Exception {
  const UnsupportedImageException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Exception thrown when loading or running the local ML model fails.
class ModelInferenceException implements Exception {
  const ModelInferenceException(this.message, [this.cause]);
  final String message;
  final Object? cause;

  @override
  String toString() => message;
}

/// Contract for local image recognition classifiers.
abstract class ImageClassifier {
  bool get isLoaded;

  /// Ensures the local model and labels are loaded into memory.
  Future<void> ensureLoaded();

  /// Classifies raw encoded image [imageBytes] (e.g. JPEG, PNG, WebP, GIF, BMP).
  Future<List<ClassificationPrediction>> classifyBytes(Uint8List imageBytes);

  void dispose();
}

/// Preprocessing and decoding helpers matching MediaPipe's EfficientNet-Lite0
/// float32 ImageNet classifier (`assets/models/efficientnet_lite0.tflite`).
///
/// Verified model metadata:
/// - Input tensor: `[1, 224, 224, 3]` `float32`, RGB channel order
/// - Normalization: `(pixel - 127.0) / 128.0` -> `[-0.9921875, 1.0]`
/// - Output tensor: `[1, 1000]` `float32` probabilities (`labels_without_background.txt`)
class EfficientNetLite0Codec {
  static const String modelAssetPath =
      'assets/models/efficientnet_lite0.tflite';
  static const String labelsAssetPath = 'assets/models/labels.txt';
  static const int inputSize = 224;
  static const int channelCount = 3;
  static const int expectedClassCount = 1000;
  static const double normalizationMean = 127.0;
  static const double normalizationStd = 128.0;
  static const double defaultConfidenceThreshold = 0.20;
  static const int defaultMaxResults = 4;

  /// Parses newline-separated labels from `assets/models/labels.txt`.
  static List<String> parseLabels(String raw) {
    final labels = raw
        .split(RegExp(r'\r?\n'))
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList(growable: false);
    if (labels.length != expectedClassCount) {
      throw ModelInferenceException(
        'Expected $expectedClassCount model labels, found ${labels.length}.',
      );
    }
    return labels;
  }

  /// Decodes, EXIF-orients, resizes to 224x224 RGB, and normalizes [imageBytes]
  /// into a flat NHWC [Float32List] of length `224 * 224 * 3`.
  static Float32List preprocessImageBytes(Uint8List imageBytes) {
    if (imageBytes.isEmpty) {
      throw const UnsupportedImageException(
        'This file is empty. Please choose a valid image.',
      );
    }

    final img.Image? decoded;
    try {
      decoded = img.decodeImage(imageBytes);
    } catch (_) {
      throw const UnsupportedImageException(
        'Unsupported or unreadable image format. Please choose a JPEG, PNG, WebP, GIF, or BMP image.',
      );
    }
    if (decoded == null || !decoded.isValid) {
      throw const UnsupportedImageException(
        'Unsupported or unreadable image format. Please choose a JPEG, PNG, WebP, GIF, or BMP image.',
      );
    }

    final oriented = img.bakeOrientation(decoded);
    final resized = img.copyResize(
      oriented,
      width: inputSize,
      height: inputSize,
      interpolation: img.Interpolation.linear,
    );

    final rgb = _toOpaqueRgbUint8(resized);
    final rgbBytes = rgb.getBytes(order: img.ChannelOrder.rgb);
    final input = Float32List(inputSize * inputSize * channelCount);
    for (var i = 0; i < input.length; i++) {
      input[i] = (rgbBytes[i] - normalizationMean) / normalizationStd;
    }
    return input;
  }

  /// Converts [image] to 8-bit 3-channel RGB, compositing alpha over white.
  static img.Image _toOpaqueRgbUint8(img.Image image) {
    if (!image.hasAlpha) {
      return image.convert(
        format: img.Format.uint8,
        numChannels: 3,
        noAnimation: true,
      );
    }

    final rgba = image.convert(
      format: img.Format.uint8,
      numChannels: 4,
      noAnimation: true,
    );
    final rgb = img.Image(
      width: rgba.width,
      height: rgba.height,
      format: img.Format.uint8,
      numChannels: 3,
    );
    for (var y = 0; y < rgba.height; y++) {
      for (var x = 0; x < rgba.width; x++) {
        final p = rgba.getPixel(x, y);
        final a = p.a / 255.0;
        final invA = 1.0 - a;
        final r = (p.r * a + 255.0 * invA).round().clamp(0, 255);
        final g = (p.g * a + 255.0 * invA).round().clamp(0, 255);
        final b = (p.b * a + 255.0 * invA).round().clamp(0, 255);
        rgb.setPixelRgb(x, y, r, g, b);
      }
    }
    return rgb;
  }

  /// Decodes model output scores into sorted top [ClassificationPrediction]s
  /// meeting [confidenceThreshold].
  static List<ClassificationPrediction> decodePredictions(
    Float32List scores,
    List<String> labels, {
    double confidenceThreshold = defaultConfidenceThreshold,
    int maxResults = defaultMaxResults,
  }) {
    if (scores.length != labels.length) {
      throw ModelInferenceException(
        'Model output size (${scores.length}) does not match labels (${labels.length}).',
      );
    }

    final probabilities = _ensureProbabilities(scores);
    final candidates = <ClassificationPrediction>[];
    for (var i = 0; i < probabilities.length; i++) {
      final confidence = probabilities[i];
      if (confidence.isFinite && confidence >= confidenceThreshold) {
        candidates.add(
          ClassificationPrediction(
            index: i,
            label: labels[i],
            confidence: confidence.clamp(0.0, 1.0),
          ),
        );
      }
    }

    candidates.sort((a, b) => b.confidence.compareTo(a.confidence));
    if (candidates.length <= maxResults) {
      return candidates;
    }
    return candidates.sublist(0, maxResults);
  }

  static Float32List _ensureProbabilities(Float32List scores) {
    var minVal = double.infinity;
    var maxVal = double.negativeInfinity;
    var sum = 0.0;
    for (final v in scores) {
      if (!v.isFinite) {
        throw const ModelInferenceException(
          'Model produced non-finite confidence values.',
        );
      }
      if (v < minVal) minVal = v;
      if (v > maxVal) maxVal = v;
      sum += v;
    }
    if (minVal >= -1e-4 && maxVal <= 1.0001 && sum >= 0.95 && sum <= 1.05) {
      return scores;
    }

    // Fallback softmax in case a raw logits tensor is supplied.
    final probs = Float32List(scores.length);
    var expSum = 0.0;
    for (var i = 0; i < scores.length; i++) {
      final e = math.exp(scores[i] - maxVal);
      probs[i] = e;
      expSum += e;
    }
    if (expSum <= 0) return probs;
    for (var i = 0; i < probs.length; i++) {
      probs[i] /= expSum;
    }
    return probs;
  }
}

/// On-device image classifier powered by `flutter_litert` (`CompiledModel`).
///
/// Runs locally in the browser via self-hosted LiteRT.js WASM (`web/litertjs/`)
/// and locally on native devices via bundled LiteRT libraries.
class LiteRtImageClassifier implements ImageClassifier {
  LiteRtImageClassifier({
    AssetBundle? bundle,
    this.confidenceThreshold =
        EfficientNetLite0Codec.defaultConfidenceThreshold,
    this.maxResults = EfficientNetLite0Codec.defaultMaxResults,
  }) : _bundle = bundle ?? rootBundle;

  final AssetBundle _bundle;
  final double confidenceThreshold;
  final int maxResults;

  CompiledModel? _model;
  List<String>? _labels;
  Future<void>? _loadingFuture;
  bool _disposed = false;
  bool _inferencing = false;

  @override
  bool get isLoaded => _model != null && _labels != null;

  @override
  Future<void> ensureLoaded() {
    if (_disposed) {
      return Future<void>.error(
        const ModelInferenceException('Classifier has already been disposed.'),
      );
    }
    if (isLoaded) return Future<void>.value();
    return _loadingFuture ??= _loadInternal();
  }

  Future<void> _loadInternal() async {
    try {
      configureLocalLiteRtRuntime();

      final results = await Future.wait<Object>([
        _bundle.load(EfficientNetLite0Codec.modelAssetPath),
        _bundle.loadString(EfficientNetLite0Codec.labelsAssetPath),
      ]);

      final modelData = results[0] as ByteData;
      final modelBytes = modelData.buffer.asUint8List(
        modelData.offsetInBytes,
        modelData.lengthInBytes,
      );
      final labels = EfficientNetLite0Codec.parseLabels(results[1] as String);

      final compiled = await CompiledModel.fromBufferWithConfigAsync(
        modelBytes,
        config: const CompiledModelConfig.cpu(),
      );

      if (_disposed) {
        compiled.close();
        return;
      }

      _validateModelSignature(compiled);
      _model = compiled;
      _labels = labels;
    } on ModelInferenceException {
      _loadingFuture = null;
      rethrow;
    } catch (error) {
      _loadingFuture = null;
      throw ModelInferenceException(
        'Could not load the on-device AI model. Please reload and try again.',
        error,
      );
    }
  }

  void _validateModelSignature(CompiledModel model) {
    final expectedInputLength =
        EfficientNetLite0Codec.inputSize *
        EfficientNetLite0Codec.inputSize *
        EfficientNetLite0Codec.channelCount;
    if (model.inputCount < 1 || model.outputCount < 1) {
      model.close();
      throw const ModelInferenceException(
        'Local model has an unexpected tensor count.',
      );
    }
    if (model.inputTensorTypes.first != TensorType.float32 ||
        model.outputTensorTypes.first != TensorType.float32) {
      model.close();
      throw const ModelInferenceException(
        'Local model does not use float32 input/output tensors.',
      );
    }
    if (model.inputByteSizes.first != expectedInputLength * 4 ||
        model.outputByteSizes.first !=
            EfficientNetLite0Codec.expectedClassCount * 4) {
      model.close();
      throw const ModelInferenceException(
        'Local model tensor dimensions do not match 224x224x3 -> 1000.',
      );
    }
  }

  @override
  Future<List<ClassificationPrediction>> classifyBytes(
    Uint8List imageBytes,
  ) async {
    await ensureLoaded();
    if (_disposed) {
      throw const ModelInferenceException(
        'Classifier has already been disposed.',
      );
    }

    final model = _model;
    final labels = _labels;
    if (model == null || labels == null) {
      throw const ModelInferenceException('Local AI model is not ready.');
    }

    final inputTensor = EfficientNetLite0Codec.preprocessImageBytes(imageBytes);

    _inferencing = true;
    try {
      final outputs = await model.runAsync(<Float32List>[inputTensor]);
      if (outputs.isEmpty) {
        throw const ModelInferenceException('Local model returned no outputs.');
      }
      return EfficientNetLite0Codec.decodePredictions(
        outputs.first,
        labels,
        confidenceThreshold: confidenceThreshold,
        maxResults: maxResults,
      );
    } on ModelInferenceException {
      rethrow;
    } catch (error) {
      throw ModelInferenceException(
        'On-device recognition failed for this image.',
        error,
      );
    } finally {
      _inferencing = false;
      if (_disposed) {
        _model?.close();
        _model = null;
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    if (!_inferencing) {
      _model?.close();
      _model = null;
    }
  }
}
