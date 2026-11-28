import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nuskha_pms/domain/services/photo_clean.dart';

/// A bill-like page: rows of small dark print on off-white paper.
img.Image page() {
  final im = img.Image(width: 1200, height: 900);
  img.fill(im, color: img.ColorRgb8(246, 244, 238));
  for (var r = 0; r < 24; r++) {
    img.drawString(im, 'BRIKUFF LS JR SYP 300490 BRK26001 10.0+3.0 07/27 49.92 65.53 499.20',
        font: img.arial14, x: 40, y: 40 + r * 34, color: img.ColorRgb8(30, 30, 30));
  }
  return im;
}

Uint8List gray(img.Image im) {
  final g = Uint8List(im.width * im.height);
  var i = 0;
  for (final p in im) {
    g[i++] = ((p.r * 77 + p.g * 150 + p.b * 29) / 256).floor();
  }
  return g;
}

void main() {
  test('a crisp bill photo is sharp; a shaken or out-of-focus one is blurry', () {
    final crisp = page();
    final soft = img.gaussianBlur(page(), radius: 1);
    final blurred = img.gaussianBlur(page(), radius: 3);
    final s0 = sharpness(gray(crisp), crisp.width, crisp.height);
    final s1 = sharpness(gray(soft), soft.width, soft.height);
    final s3 = sharpness(gray(blurred), blurred.width, blurred.height);
    // ignore: avoid_print
    print('sharpness crisp $s0 soft $s1 blurred $s3');
    expect(s0, greaterThan(s1));
    expect(s1, greaterThan(s3));
    expect(s0, greaterThan(blurrySharpness));
    expect(s3, lessThan(blurrySharpness));
    final blank = img.Image(width: 400, height: 300);
    img.fill(blank, color: img.ColorRgb8(250, 250, 250));
    expect(sharpness(gray(blank), 400, 300), 0);
  });

  test('sharpening brings a blurred photo\'s edges back', () {
    final blurred = img.gaussianBlur(page(), radius: 2);
    final g = gray(blurred);
    final before = sharpness(g, blurred.width, blurred.height);
    final after = sharpness(sharpen(g, blurred.width, blurred.height, amount: 1.5), blurred.width, blurred.height);
    expect(after, greaterThan(before * 1.5));
    // Paper stays paper: sharpening a flat area changes nothing.
    final flat = Uint8List.fromList(List.filled(100, 200));
    expect(sharpen(flat, 10, 10, amount: 2), everyElement(200));
  });
}
