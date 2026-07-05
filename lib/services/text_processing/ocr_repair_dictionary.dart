import 'package:flutter/material.dart';

class OcrRepairDictionary {

  static const Map<String, String> repairs = {

    // Common OCR mistakes
    'gycerin': 'glycerin',
    'gycerine': 'glycerin',

    'tromemine': 'tromethamine',
    'trometh': 'tromethamine',

    'hydroxyett': 'hydroxyethyl',
    'hydroxyethy': 'hydroxyethyl',

    'officinanum': 'officinarum',

    'triaria': 'matricaria',

    'centella atica': 'centella asiatica',
    'phellinus ellinus': 'phellinus linteus',

    'parnthe': 'panthenol',

    'snall': 'snail',

    'gycol': 'glycol',

    'centela': 'centella',
    'phelinus': 'phellinus',

    'secreton': 'secretion',
    'fltrate': 'filtrate',

    'butyene': 'butylene',

    'hydrolyzer': 'hydrolyzed',
    'hydrolyzedr': 'hydrolyzed',

    'propar diol': 'propanediol',
    'propar-diol': 'propanediol',

    'rosenary': 'rosemary',
    'olve': 'olive',

    'centlla': 'centella',
    'extrad': 'extract',
    'etrad': 'extract',
    'etrac': 'extract',

    'alantoin': 'allantoin',
    'pantheno': 'panthenol',

    'hydrayacetophenone': 'hydroxyacetophenone',
    'hydroxyace': 'hydroxyacetophenone',

    'linaloal': 'linalool',
    'unalool': 'linalool',

    'recutitaa': 'recutita',
    'officinals': 'officinalis',

  };

  static String repair(String text) {
    String result = text;
    repairs.forEach((wrong, correct) {

      if (
          result.toLowerCase().contains(
            wrong.toLowerCase(),
          )
      ) {
        debugPrint(
          'OCR FIX: $wrong -> $correct',
        );
      }

      result = result.replaceAll(
        RegExp(
          wrong,
          caseSensitive: false,
        ),
        correct,
      );

    });

    if (result != text) {
      debugPrint(
        'OCR REPAIR: $text -> $result',
      );
    }

    return result;
  }
}