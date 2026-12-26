# How fast is it?

`measure.dart` runs the real app in release mode with a shop's worth of made-up
data (1,500 medicines, 4,000 bills; it cannot reach the live store), works it by
itself and writes down what every step took. `.github/workflows/speed.yml` does
that on a Windows machine **without a graphics card**, which is harder than any
laptop in a shop: what is smooth there is smooth everywhere. It starts when
something in this folder is pushed.

On your own machine:

    flutter build windows --release -t speed/measure.dart
    set SPEED_OUT=speed.txt && build\windows\x64\runner\Release\MedBills.exe --skia

`PLACE` chooses the theme (`green`, `forest`, `christmas`, …), `STEPS` some of
the steps (`typing,complete`; `standing` measures what each page costs just
being shown). `--impeller` and `--skia` choose the renderer.

## What was learned (26 Dec 2026)

- The renderer Flutter now takes on Windows (Impeller) remembers nothing: any
  change, a letter typed or a lamp that twinkles, draws the whole window anew.
  So nothing may move while somebody works, and what is costly to draw is
  printed once and shown as a photo (`scenery/prints.dart`).
- Half see-through (`Opacity`, `FadeTransition`) doubles the cost of a thing.
- Firestore sends every record of a query again for each change: long lists
  are followed in parts (`data/live_parts.dart`).
- What nobody sees must not be built (`widgets/sleeper.dart`).
