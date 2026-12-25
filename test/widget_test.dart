import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:sort_smart/main.dart';
import 'package:sort_smart/src/image_classifier.dart';
import 'package:sort_smart/src/sorting_advice.dart';

class _FakeClassifier implements ImageClassifier {
  _FakeClassifier({required this.onClassify, this.initiallyLoaded = true});

  final Future<List<ClassificationPrediction>> Function(Uint8List bytes)
  onClassify;
  final bool initiallyLoaded;

  @override
  bool get isLoaded => initiallyLoaded;

  @override
  Future<void> ensureLoaded() async {}

  @override
  Future<List<ClassificationPrediction>> classifyBytes(Uint8List imageBytes) =>
      onClassify(imageBytes);

  @override
  void dispose() {}
}

Uint8List _samplePngBytes() {
  final sample = img.Image(width: 8, height: 8);
  for (final pixel in sample) {
    pixel
      ..r = 255
      ..g = 127
      ..b = 0;
  }
  return Uint8List.fromList(img.encodePng(sample));
}

Future<void> _selectGalleryPhoto(WidgetTester tester) async {
  await tester.tap(find.text('Tap to choose an item photo'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Choose from gallery'));
  await tester.pump();
}

void main() {
  group('EfficientNetLite0Codec', () {
    test(
      'preprocesses valid image bytes to normalized 224x224 RGB float32',
      () {
        final png = _samplePngBytes();
        final tensor = EfficientNetLite0Codec.preprocessImageBytes(png);

        expect(tensor.length, 224 * 224 * 3);
        // R=255 -> (255 - 127) / 128 = 1.0
        expect(tensor[0], closeTo(1.0, 1e-5));
        // G=127 -> (127 - 127) / 128 = 0.0
        expect(tensor[1], closeTo(0.0, 1e-5));
        // B=0 -> (0 - 127) / 128 = -0.9921875
        expect(tensor[2], closeTo(-0.9921875, 1e-5));
      },
    );

    test('throws UnsupportedImageException on empty or invalid bytes', () {
      expect(
        () => EfficientNetLite0Codec.preprocessImageBytes(Uint8List(0)),
        throwsA(isA<UnsupportedImageException>()),
      );
      expect(
        () => EfficientNetLite0Codec.preprocessImageBytes(
          Uint8List.fromList([1, 2, 3, 4, 5]),
        ),
        throwsA(isA<UnsupportedImageException>()),
      );
    });

    test('decodes top predictions above threshold in descending order', () {
      final labels = List<String>.generate(1000, (i) => 'label_$i');
      labels[10] = 'water bottle';
      labels[20] = 'pop bottle';
      labels[30] = 'cup';

      final scores = Float32List(1000);
      scores[10] = 0.55;
      scores[20] = 0.25;
      scores[30] = 0.10;
      scores[0] = 0.10;

      final results = EfficientNetLite0Codec.decodePredictions(
        scores,
        labels,
        confidenceThreshold: 0.20,
      );

      expect(results.length, 2);
      expect(results[0].label, 'water bottle');
      expect(results[0].confidence, closeTo(0.55, 1e-5));
      expect(results[1].label, 'pop bottle');
    });
  });

  group('adviceForLabel', () {
    test('maps recognized categories cautiously without false-matching', () {
      expect(adviceForLabel('water bottle').title, 'Check container rules');
      expect(adviceForLabel('wine bottle').title, 'Glass: check first');
      expect(adviceForLabel('carton').title, 'Paper & cardboard');
      expect(adviceForLabel('milk can').title, 'Check metal rules');
      expect(adviceForLabel('banana').title, 'Food scraps & organics');

      // Words containing "can" or "box" that are not metal cans/boxes.
      expect(adviceForLabel('pelican').title, 'Check before sorting');
      expect(adviceForLabel('candle').title, 'Check before sorting');
      expect(adviceForLabel('box turtle').title, 'Check before sorting');
    });
  });

  group('SortSmartApp widget', () {
    testWidgets('renders initial on-device UI and local-rules disclaimer', (
      WidgetTester tester,
    ) async {
      final classifier = _FakeClassifier(onClassify: (_) async => const []);
      await tester.pumpWidget(SortSmartApp(classifier: classifier));

      expect(find.text('SortSmart'), findsOneWidget);
      expect(find.text('ON DEVICE'), findsOneWidget);
      expect(find.text('Tap to choose an item photo'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.textContaining('local rules may differ'),
        200,
        scrollable: find.byType(Scrollable),
      );
      expect(find.textContaining('local rules may differ'), findsOneWidget);
    });

    testWidgets('displays loading, result label, confidence, and advice', (
      WidgetTester tester,
    ) async {
      final completer = Completer<List<ClassificationPrediction>>();
      final classifier = _FakeClassifier(
        initiallyLoaded: false,
        onClassify: (_) => completer.future,
      );
      final samplePng = _samplePngBytes();

      await tester.pumpWidget(
        SortSmartApp(
          classifier: classifier,
          pickImageBytes: (_) async => samplePng,
        ),
      );

      await _selectGalleryPhoto(tester);
      await tester.pump(); // Allow post-zero-delay frame.

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -180));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(
        find.text('Loading local AI model and inspecting your item…'),
        findsOneWidget,
      );

      completer.complete(const [
        ClassificationPrediction(
          index: 898,
          label: 'water bottle',
          confidence: 0.72,
        ),
        ClassificationPrediction(
          index: 737,
          label: 'pop bottle',
          confidence: 0.21,
        ),
      ]);
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('We spotted: water bottle'),
        200,
        scrollable: find.byType(Scrollable),
      );
      expect(find.text('We spotted: water bottle'), findsOneWidget);
      expect(find.text('72%'), findsOneWidget);
      expect(find.text('CHECK CONTAINER RULES'), findsOneWidget);
      expect(find.textContaining('ALSO DETECTED'), findsOneWidget);
    });

    testWidgets('handles nothing recognized without crashing', (
      WidgetTester tester,
    ) async {
      final classifier = _FakeClassifier(onClassify: (_) async => const []);
      final samplePng = _samplePngBytes();

      await tester.pumpWidget(
        SortSmartApp(
          classifier: classifier,
          pickImageBytes: (_) async => samplePng,
        ),
      );

      await _selectGalleryPhoto(tester);
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.textContaining('Nothing clearly recognized'),
        200,
        scrollable: find.byType(Scrollable),
      );
      expect(find.textContaining('Nothing clearly recognized'), findsOneWidget);
    });

    testWidgets('handles unsupported images gracefully', (
      WidgetTester tester,
    ) async {
      final unsupportedClassifier = _FakeClassifier(
        onClassify: (_) async =>
            throw const UnsupportedImageException('Unsupported image file.'),
      );

      await tester.pumpWidget(
        SortSmartApp(
          classifier: unsupportedClassifier,
          pickImageBytes: (_) async => Uint8List.fromList([0, 1, 2]),
        ),
      );

      await _selectGalleryPhoto(tester);
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Unsupported image file.'),
        200,
        scrollable: find.byType(Scrollable),
      );
      expect(find.text('Unsupported image file.'), findsOneWidget);
    });

    testWidgets('handles model errors gracefully', (WidgetTester tester) async {
      final modelErrorClassifier = _FakeClassifier(
        onClassify: (_) async =>
            throw const ModelInferenceException('Local model load failed.'),
      );

      await tester.pumpWidget(
        SortSmartApp(
          classifier: modelErrorClassifier,
          pickImageBytes: (_) async => _samplePngBytes(),
        ),
      );

      await _selectGalleryPhoto(tester);
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Local model load failed.'),
        200,
        scrollable: find.byType(Scrollable),
      );
      expect(find.text('Local model load failed.'), findsOneWidget);
    });
  });
}
