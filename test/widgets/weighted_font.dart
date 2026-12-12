// A font whose width follows its weight, for tests of text measured under
// the system's Bold Text (DUO-33). The default test font draws every glyph
// 1 em wide at every weight, so a measurement that forgets Bold Text cannot
// fail with it; static faces (Roboto Regular/Bold) do not help either: the
// labels' w600 already resolves to the Bold face. A variable font maps
// every FontWeight onto its weight axis, so w600 and w700 differ.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The family [loadWeightedFont] registers.
const String kWeightedFontFamily = 'WeightedTestFont';

/// Registers the Flutter SDK's variable Roboto Slab (the engine's own test
/// font) as [kWeightedFontFamily]. Call from `setUpAll`.
Future<void> loadWeightedFont() async {
  final root = Platform.environment['FLUTTER_ROOT'] ??
      File(Platform.resolvedExecutable)
          .parent // darwin-x64 (or linux-x64 …)
          .parent // engine
          .parent // artifacts
          .parent // cache
          .parent // bin
          .parent
          .path;
  final font = File('$root/engine/src/flutter/txt/third_party/fonts/'
      'RobotoSlab-VariableFont_wght.ttf');
  if (!font.existsSync()) fail('variable test font not found: ${font.path}');
  final loader = FontLoader(kWeightedFontFamily)
    ..addFont(Future.value(ByteData.sublistView(font.readAsBytesSync())));
  await loader.load();
}
