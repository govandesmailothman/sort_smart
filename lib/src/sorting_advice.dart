import 'package:flutter/material.dart';

/// A single recognized object label and its confidence score in `[0.0, 1.0]`.
class ClassificationPrediction {
  const ClassificationPrediction({
    required this.index,
    required this.label,
    required this.confidence,
  });

  final int index;
  final String label;
  final double confidence;
}

/// Cautious sorting guidance derived from a recognized object label.
class SortingAdvice {
  const SortingAdvice(this.title, this.detail, this.icon, this.color);

  final String title;
  final String detail;
  final IconData icon;
  final Color color;
}

const _excludedLabels = <String>{
  'ashcan',
  'bookcase',
  'bookshop',
  'box turtle',
  'boxer',
  'can opener',
  'garbage truck',
  'hourglass',
  'pencil box',
  'plate rack',
  'sunglass',
  'sunglasses',
};

const _plasticOrContainerTerms = <String>[
  'water bottle',
  'pop bottle',
  'pill bottle',
  'water jug',
  'plastic bag',
  'bottlecap',
  'bucket',
  'soap dispenser',
  'plastic',
  'bottle',
  'jug',
  'container',
];

const _paperOrCardboardTerms = <String>[
  'paper towel',
  'toilet tissue',
  'comic book',
  'book jacket',
  'carton',
  'cardboard',
  'envelope',
  'notebook',
  'packet',
  'menu',
  'paper',
  'book',
];

const _metalTerms = <String>[
  'milk can',
  'tin can',
  'soda can',
  'frying pan',
  'teapot',
  'aluminum',
  'metal',
  'tin',
  'foil',
  'can',
  'wok',
];

const _glassTerms = <String>[
  'wine bottle',
  'beer bottle',
  'beer glass',
  'whiskey jug',
  'measuring cup',
  'goblet',
  'glass',
  'jar',
  'vase',
  'perfume',
];

const _foodOrOrganicTerms = <String>[
  'custard apple',
  'granny smith',
  'head cabbage',
  'bell pepper',
  'meat loaf',
  'mashed potato',
  'ice cream',
  'pineapple',
  'pomegranate',
  'cauliflower',
  'strawberry',
  'artichoke',
  'cheeseburger',
  'mushroom',
  'broccoli',
  'zucchini',
  'cucumber',
  'spaghetti',
  'guacamole',
  'vegetable',
  'banana',
  'orange',
  'lemon',
  'apple',
  'bagel',
  'pretzel',
  'pizza',
  'hotdog',
  'burrito',
  'espresso',
  'acorn',
  'corn',
  'fig',
  'jackfruit',
  'salad',
  'fruit',
  'food',
];

/// Returns cautious sorting guidance for a recognized object [label].
///
/// The classifier identifies everyday object categories rather than material
/// composition, so guidance asks users to verify symbols and local rules.
SortingAdvice adviceForLabel(String label) {
  final normalized = label.trim().toLowerCase();
  if (normalized.isEmpty || _excludedLabels.contains(normalized)) {
    return _fallbackAdvice;
  }

  // Check specific glass labels before generic "bottle" matching so items like
  // "wine bottle" or "beer bottle" map to glass guidance rather than plastic.
  if (_matchesAnyWordOrPhrase(normalized, _glassTerms)) {
    return const SortingAdvice(
      'Glass: check first',
      'This looks like a glass bottle, jar, or glassware, though a photo cannot confirm its material. Bottles and jars are often accepted, while drinking glasses and ceramics usually are not.',
      Icons.wine_bar_outlined,
      Color(0xFFD6F2DD),
    );
  }
  if (_matchesAnyWordOrPhrase(normalized, _plasticOrContainerTerms)) {
    return const SortingAdvice(
      'Check container rules',
      'This looks like a bottle, jug, or container, though a photo cannot confirm whether it is plastic or another material. Empty and rinse it, then check local rules.',
      Icons.local_drink_outlined,
      Color(0xFFD9ECFF),
    );
  }
  if (_matchesAnyWordOrPhrase(normalized, _paperOrCardboardTerms)) {
    return const SortingAdvice(
      'Paper & cardboard',
      'This looks like a paper or cardboard item. Clean, dry paper and cartons may go in paper recycling, while soiled or coated items often belong elsewhere—check local rules.',
      Icons.article_outlined,
      Color(0xFFFFE7A8),
    );
  }
  if (_matchesAnyWordOrPhrase(normalized, _metalTerms)) {
    return const SortingAdvice(
      'Check metal rules',
      'This looks like a metal item or can, though material composition cannot be verified from a photo. Empty it first and check local collection rules.',
      Icons.inventory_2_outlined,
      Color(0xFFE5D8FF),
    );
  }
  if (_matchesAnyWordOrPhrase(normalized, _foodOrOrganicTerms)) {
    return const SortingAdvice(
      'Food scraps & organics',
      'This looks like food or organic matter. A food-waste or compost bin may be an option if one is available in your area.',
      Icons.compost_outlined,
      Color(0xFFF4D9C5),
    );
  }

  return _fallbackAdvice;
}

const _fallbackAdvice = SortingAdvice(
  'Check before sorting',
  'The model recognized an item, but material composition cannot be determined from a photo. Look for a recycling symbol or check your local waste guide.',
  Icons.search_rounded,
  Color(0xFFE6EBDD),
);

bool _matchesAnyWordOrPhrase(String value, List<String> terms) {
  for (final term in terms) {
    if (term.contains(' ')) {
      if (value == term || value.contains(term)) {
        return true;
      }
    } else {
      final pattern = RegExp('(^|\\b)${RegExp.escape(term)}(\$|\\b)');
      if (pattern.hasMatch(value)) {
        return true;
      }
    }
  }
  return false;
}
