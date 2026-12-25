import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'src/image_classifier.dart';
import 'src/sorting_advice.dart';

void main() => runApp(const SortSmartApp());

const _ink = Color(0xFF17251D);
const _green = Color(0xFF26734D);
const _lime = Color(0xFFD8F36A);
const _paper = Color(0xFFF5F6EF);

typedef ImageBytesPicker = Future<Uint8List?> Function(ImageSource source);

class SortSmartApp extends StatelessWidget {
  const SortSmartApp({super.key, this.classifier, this.pickImageBytes});

  final ImageClassifier? classifier;
  final ImageBytesPicker? pickImageBytes;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'SortSmart',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: _paper,
      colorScheme: ColorScheme.fromSeed(seedColor: _green),
      fontFamily: 'Roboto',
    ),
    home: SortHomePage(classifier: classifier, pickImageBytes: pickImageBytes),
  );
}

class SortHomePage extends StatefulWidget {
  const SortHomePage({super.key, this.classifier, this.pickImageBytes});

  final ImageClassifier? classifier;
  final ImageBytesPicker? pickImageBytes;

  @override
  State<SortHomePage> createState() => _SortHomePageState();
}

class _SortHomePageState extends State<SortHomePage> {
  final _picker = ImagePicker();
  late final ImageClassifier _classifier;
  late final bool _ownsClassifier;

  Uint8List? _photoBytes;
  List<ClassificationPrediction> _predictions = const [];
  bool _busy = false;
  bool _isErrorMessage = false;
  String? _statusText;
  String? _message;

  @override
  void initState() {
    super.initState();
    _ownsClassifier = widget.classifier == null;
    _classifier = widget.classifier ?? LiteRtImageClassifier();
    // Warm up the bundled model & local runtime in the background when running
    // interactively; errors are surfaced cleanly if/when classification runs.
    if (_ownsClassifier) {
      unawaited(_classifier.ensureLoaded().catchError((_) {}));
    }
  }

  @override
  void dispose() {
    if (_ownsClassifier) {
      _classifier.dispose();
    }
    super.dispose();
  }

  Future<Uint8List?> _defaultPickImageBytes(ImageSource source) async {
    final image = await _picker.pickImage(
      source: source,
      imageQuality: 88,
      maxWidth: 1600,
    );
    if (image == null) return null;
    return image.readAsBytes();
  }

  Future<void> _choosePhoto(ImageSource source) async {
    try {
      final bytes = await (widget.pickImageBytes ?? _defaultPickImageBytes)(
        source,
      );
      if (bytes == null || !mounted) return;

      final needsModelLoad = !_classifier.isLoaded;
      setState(() {
        _photoBytes = bytes;
        _predictions = const [];
        _message = null;
        _isErrorMessage = false;
        _busy = true;
        _statusText = needsModelLoad
            ? 'Loading local AI model and inspecting your item…'
            : 'Looking at your item on this device…';
      });

      // Yield a frame so the loading state renders before CPU decoding/inference.
      await Future<void>.delayed(Duration.zero);
      if (!mounted) return;

      final result = await _classifier.classifyBytes(bytes);
      if (!mounted) return;
      setState(() {
        _predictions = result;
        _busy = false;
        _statusText = null;
        if (result.isEmpty) {
          _isErrorMessage = false;
          _message =
              'Nothing clearly recognized. Try a closer, well-lit photo with a plain background.';
        }
      });
    } on UnsupportedImageException catch (error) {
      if (!mounted) return;
      setState(() {
        _photoBytes = null;
        _predictions = const [];
        _busy = false;
        _statusText = null;
        _isErrorMessage = true;
        _message = error.message;
      });
    } on ModelInferenceException catch (error) {
      if (!mounted) return;
      setState(() {
        _predictions = const [];
        _busy = false;
        _statusText = null;
        _isErrorMessage = true;
        _message = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _predictions = const [];
        _busy = false;
        _statusText = null;
        _isErrorMessage = true;
        _message = 'Could not inspect this image. Please try another photo.';
      });
    }
  }

  Future<void> _showPhotoOptions() async {
    if (kIsWeb) {
      await _choosePhoto(ImageSource.gallery);
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: _paper,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Add a photo',
                  style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: 14),
              _OptionTile(
                icon: Icons.photo_camera_outlined,
                title: 'Take a photo',
                subtitle: 'Use your camera',
                onTap: () {
                  Navigator.pop(context);
                  _choosePhoto(ImageSource.camera);
                },
              ),
              _OptionTile(
                icon: Icons.photo_library_outlined,
                title: 'Choose from gallery',
                subtitle: 'Pick an existing photo',
                onTap: () {
                  Navigator.pop(context);
                  _choosePhoto(ImageSource.gallery);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final topPrediction = _predictions.isEmpty ? null : _predictions.first;
    final advice = topPrediction == null
        ? null
        : adviceForLabel(topPrediction.label);

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(22, 18, 22, 32),
                  sliver: SliverList(
                    delegate: SliverChildListDelegate([
                      _header(),
                      const SizedBox(height: 26),
                      _hero(),
                      const SizedBox(height: 24),
                      _photoCard(),
                      if (_busy) ...[
                        const SizedBox(height: 20),
                        _WorkingCard(
                          label:
                              _statusText ??
                              'Looking at your item on this device…',
                        ),
                      ],
                      if (advice != null && topPrediction != null) ...[
                        const SizedBox(height: 20),
                        _resultCard(topPrediction, advice),
                      ],
                      if (_message != null) ...[
                        const SizedBox(height: 16),
                        _messageCard(_message!, isError: _isErrorMessage),
                      ],
                      const SizedBox(height: 22),
                      _howItWorks(),
                      const SizedBox(height: 18),
                      _privacyNote(),
                    ]),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _header() => Row(
    children: [
      Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: _green,
          borderRadius: BorderRadius.circular(14),
        ),
        child: const Icon(Icons.eco_rounded, color: Colors.white),
      ),
      const SizedBox(width: 11),
      const Text(
        'SortSmart',
        style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
      ),
      const Spacer(),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(30),
        ),
        child: const Row(
          children: [
            Icon(Icons.wifi_off_rounded, size: 15, color: _green),
            SizedBox(width: 5),
            Text(
              'ON DEVICE',
              style: TextStyle(
                fontSize: 10,
                letterSpacing: 0.8,
                fontWeight: FontWeight.w800,
                color: _green,
              ),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _hero() => Container(
    padding: const EdgeInsets.fromLTRB(22, 23, 22, 22),
    decoration: BoxDecoration(
      color: _ink,
      borderRadius: BorderRadius.circular(28),
    ),
    child: Stack(
      children: [
        Positioned(
          right: -1,
          top: 2,
          child: Icon(
            Icons.recycling_rounded,
            size: 86,
            color: Colors.white.withValues(alpha: 0.09),
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: _lime,
                borderRadius: BorderRadius.circular(30),
              ),
              child: const Text(
                'A LITTLE SMARTER, A LITTLE GREENER',
                style: TextStyle(
                  color: _ink,
                  fontSize: 9,
                  letterSpacing: 0.75,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            const SizedBox(height: 18),
            const Text(
              'Where does it\ngo from here?',
              style: TextStyle(
                color: Colors.white,
                fontSize: 30,
                height: 1.08,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
              ),
            ),
            const SizedBox(height: 11),
            Text(
              'Choose an item photo. Get a quick local sorting tip.',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.72),
                fontSize: 13,
                height: 1.4,
              ),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _photoCard() => InkWell(
    onTap: _busy ? null : _showPhotoOptions,
    borderRadius: BorderRadius.circular(25),
    child: Container(
      height: 224,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0xFFE4E8DC),
        borderRadius: BorderRadius.circular(25),
        border: Border.all(color: Colors.white, width: 3),
      ),
      child: _photoBytes == null
          ? Stack(
              children: [
                Positioned(
                  right: 16,
                  bottom: -12,
                  child: Icon(
                    Icons.spa_rounded,
                    size: 130,
                    color: _green.withValues(alpha: 0.08),
                  ),
                ),
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 54,
                        height: 54,
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.add_a_photo_outlined,
                          color: _green,
                          size: 24,
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Tap to choose an item photo',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: _ink,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        kIsWeb
                            ? 'Runs locally in your browser (JPEG, PNG, WebP)'
                            : 'Camera or photo library',
                        style: TextStyle(
                          fontSize: 12,
                          color: _ink.withValues(alpha: 0.58),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            )
          : Stack(
              fit: StackFit.expand,
              children: [
                Image.memory(
                  _photoBytes!,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.broken_image_outlined,
                          size: 36,
                          color: _ink.withValues(alpha: 0.5),
                        ),
                        const SizedBox(height: 8),
                        const Text('Image preview unavailable'),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  right: 12,
                  top: 12,
                  child: IconButton.filledTonal(
                    tooltip: 'Choose another photo',
                    onPressed: _busy ? null : _showPhotoOptions,
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ),
              ],
            ),
    ),
  );

  Widget _resultCard(
    ClassificationPrediction prediction,
    SortingAdvice advice,
  ) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: advice.color,
      borderRadius: BorderRadius.circular(24),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 43,
              height: 43,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(advice.icon, color: _ink),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    advice.title.toUpperCase(),
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'We spotted: ${prediction.label}',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              '${(prediction.confidence * 100).round()}%',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: _ink.withValues(alpha: 0.7),
              ),
            ),
          ],
        ),
        const SizedBox(height: 15),
        Container(height: 1, color: _ink.withValues(alpha: 0.12)),
        const SizedBox(height: 13),
        Text(advice.detail, style: const TextStyle(fontSize: 13, height: 1.45)),
        const SizedBox(height: 10),
        Text(
          'General guidance only — local recycling rules may differ.',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: _ink.withValues(alpha: 0.68),
          ),
        ),
        if (_predictions.length > 1) ...[
          const SizedBox(height: 14),
          Text(
            'ALSO DETECTED  ${_predictions.skip(1).take(3).map((e) => '${e.label} (${(e.confidence * 100).round()}%)').join('  ·  ')}',
            style: TextStyle(
              fontSize: 10,
              letterSpacing: 0.4,
              fontWeight: FontWeight.w800,
              color: _ink.withValues(alpha: 0.58),
            ),
          ),
        ],
      ],
    ),
  );

  Widget _messageCard(String message, {bool isError = false}) => Container(
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(
      color: isError ? const Color(0xFFFFE1DF) : const Color(0xFFFFF1D6),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Row(
      children: [
        Icon(
          isError ? Icons.error_outline_rounded : Icons.info_outline_rounded,
          color: _ink,
        ),
        const SizedBox(width: 10),
        Expanded(child: Text(message, style: const TextStyle(fontSize: 13))),
      ],
    ),
  );

  Widget _howItWorks() => Container(
    padding: const EdgeInsets.fromLTRB(18, 17, 18, 18),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(23),
    ),
    child: const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Three easy steps',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
        ),
        SizedBox(height: 15),
        _StepRow(number: '01', text: 'Choose or snap an item photo'),
        _StepRow(
          number: '02',
          text: 'Bundled on-device AI inspects it locally',
        ),
        _StepRow(
          number: '03',
          text: 'Review the cautious tip and check local rules',
        ),
      ],
    ),
  );

  Widget _privacyNote() => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Icon(Icons.lock_outline_rounded, size: 17, color: _green),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          'Your photo, AI model, labels, and recognition stay on this device — nothing is sent to a remote AI server. Recycling suggestions are general guidance based on the recognized object; local rules may differ.',
          style: TextStyle(
            fontSize: 11,
            height: 1.4,
            color: _ink.withValues(alpha: 0.68),
          ),
        ),
      ),
    ],
  );
}

class _OptionTile extends StatelessWidget {
  const _OptionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    onTap: onTap,
    contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
    leading: CircleAvatar(
      backgroundColor: const Color(0xFFE1EBD9),
      foregroundColor: _green,
      child: Icon(icon),
    ),
    title: Text(
      title,
      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
    ),
    subtitle: Text(subtitle, style: const TextStyle(fontSize: 12)),
    trailing: const Icon(Icons.chevron_right_rounded),
  );
}

class _StepRow extends StatelessWidget {
  const _StepRow({required this.number, required this.text});
  final String number;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      children: [
        Text(
          number,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w900,
            color: _green,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            text,
            style: TextStyle(fontSize: 12, color: _ink.withValues(alpha: 0.78)),
          ),
        ),
      ],
    ),
  );
}

class _WorkingCard extends StatelessWidget {
  const _WorkingCard({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(17),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Row(
      children: [
        const SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2.5),
        ),
        const SizedBox(width: 13),
        Expanded(
          child: Text(
            label,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}
