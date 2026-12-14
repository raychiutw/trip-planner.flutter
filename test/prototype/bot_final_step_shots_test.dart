import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/features/bot/connect/prototype_bot_final_step.dart';

import '../support/hig_screenshot_scenes.dart';

final _out =
    Platform.environment['PROTO_SHOTS_OUT'] ??
    'build/proto-shots/bot-final-step';

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final p in paths) {
    final bytes = File(p).readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

void main() {
  setUpAll(() async {
    const noto = [
      'test/fixtures/fonts/noto-sans-tc/NotoSansTC-Regular.ttf',
      'test/fixtures/fonts/noto-sans-tc/NotoSansTC-Bold.ttf',
    ];
    for (final family in [
      'Roboto',
      'Menlo',
      'CupertinoSystemText',
      'CupertinoSystemDisplay',
      '.SF Pro Text',
      '.SF Pro Display',
      '.SF UI Text',
      '.SF UI Display',
      '.AppleSystemUIFont',
    ]) {
      await _loadFont(family, noto);
    }
    final icons =
        '${Platform.environment['HOME']}/.pub-cache/hosted/pub.dev/cupertino_icons-1.0.9/assets/CupertinoIcons.ttf';
    await _loadFont('packages/cupertino_icons/CupertinoIcons', [icons]);
    await _loadFont('CupertinoIcons', [icons]);
  });

  const size = Size(1170, 2532);
  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    for (final variant in protoBotFinalStepVariants.keys) {
      testWidgets('${mode.name} $variant', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        final scene = HigScene(
          'proto-$variant',
          'prototype',
          location: '$protoBotFinalStepPath?variant=$variant&shots=1',
          proof: () => find.byKey(const ValueKey('proto-for-bot')),
        );
        await runHigScene(tester, scene, mode, (_) async {
          await tester.pump(const Duration(seconds: 3));
          final view = tester.binding.renderViews.first;
          // ignore: invalid_use_of_protected_member
          final layer = view.debugLayer! as OffsetLayer;
          final bytes = await tester.runAsync(() async {
            final image = await layer.toImage(Offset.zero & size);
            final data = await image.toByteData(format: ui.ImageByteFormat.png);
            return data!.buffer.asUint8List();
          });
          final file = File('$_out/$variant-${mode.name}.png');
          file.createSync(recursive: true);
          file.writeAsBytesSync(bytes!);
        });
        await tester.pumpWidget(const SizedBox.shrink());
      }, timeout: const Timeout(Duration(seconds: 90)));
    }
  }
}
