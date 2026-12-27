import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nuskha_pms/presentation/widgets/brand_mark.dart';

void main() {
  testWidgets('the mark is a bill with a plus and a capsule, not a blot', (tester) async {
    final key = GlobalKey();
    await tester.pumpWidget(Align(
      alignment: Alignment.topLeft,
      child: RepaintBoundary(key: key, child: const BrandMark(size: 371, color: Color(0xFFFF0000))),
    ));
    final pixels = await tester.runAsync(() async {
      final image = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
      return (await image.toByteData())!;
    });
    // Points of the drawing, which is twice as large and begins at 150.
    bool inked(double x, double y) => pixels!.getUint8(((y - 150) ~/ 2 * 371 + (x - 150) ~/ 2) * 4 + 3) > 200;
    expect(inked(230, 250), isTrue, reason: 'paper');
    expect(inked(430, 364), isFalse, reason: 'the plus is cut out of it');
    expect(inked(330, 587), isFalse, reason: 'so are the lines');
    expect(inked(720, 618), isTrue, reason: 'one half of the capsule is full');
    expect(inked(590, 748), isFalse, reason: 'the other one hollow');
    expect(inked(880, 200), isFalse, reason: 'nothing beside it');
  });

  test('Windows finds the icon in every size it asks for', () {
    final ico = ByteData.sublistView(File('windows/runner/resources/app_icon.ico').readAsBytesSync());
    final sizes = {for (var i = 0; i < ico.getUint16(4, Endian.little); i++) ico.getUint8(6 + 16 * i)};
    // Title bar, taskbar and desktop at 100, 125, 150 and 200 %; 0 means 256.
    expect(sizes, containsAll([16, 20, 24, 30, 32, 36, 40, 48, 60, 64, 72, 96, 0]));
  });
}
