# How fast is it?

`measure.dart` runs the real app in release mode with a shop's worth of made-up
data (1,500 medicines, 4,000 bills; it cannot reach the live store), works it by
itself and writes down what every step took. `.github/workflows/speed.yml` does
that on a Windows machine **without a graphics card**, which is harder than any
laptop in a shop: what is smooth there is smooth everywhere. It starts when
something in this folder is pushed.

`save.dart` does the same for saving: the real Windows app, with the real
Firebase plugins, saves bills to emulators on the same machine behind a line as
slow as a shop's (`shop.mjs`), and says how long it stood still.

To compare with an older version see `speed.yml`; one from before 1.7.0 has no
`ShopBinding`: write `WidgetsFlutterBinding` there.

`seams.dart` draws every place in many sizes with the engine an Android phone
has and looks for rows, columns and points that don't belong there (job
`android-pictures`).

On your own machine:

    flutter build windows --release -t speed/measure.dart
    set SPEED_OUT=speed.txt && build\windows\x64\runner\Release\MedBills.exe --skia

`PLACE` chooses the theme (`green`, `forest`, `christmas`, …), `STEPS` some of
the steps (`typing,complete`; `standing` measures what each page costs just
being shown). `--impeller` and `--skia` choose the renderer.

## What was learned (26 Dec 2026)

- Any change, a letter typed or a lamp that twinkles, draws the whole window
  anew. So what is costly to draw is printed once and shown as a photo
  (`scenery/prints.dart`), and a picture goes on while somebody works only
  where the app has found that to be light work (`SceneClock.easy`).
- Two renderers can do the drawing. Impeller, Flutter's new default, needs a
  second and a half before anything shows, and scrolling and typing come late
  at times. Skia opens at once and is three times as light, but gives a jolt of
  40 to 400 ms when something shows for the first time. So on Windows it is
  Skia (`windows/runner/main.cpp`), and what the shop will see is drawn once
  behind the scenes (`widgets/warm_up.dart`).
- Half see-through (`Opacity`, `FadeTransition`) doubles the cost of a thing.
  A veil in the colour of the page, lifted from it, looks the same and costs
  one rectangle (`widgets/motion.dart`).
- The made-up shop has to be read like the real one, in lots of 300: all 4,000
  bills at once held the screen up for 170 ms, and that was no fault of the app.
- Firestore sends every record of a query again for each change: long lists
  are followed in parts (`data/live_parts.dart`).
- What nobody sees must not be built (`widgets/sleeper.dart`).
- The Firebase plugin for Windows holds the whole app up for every record a
  transaction reads (`save.dart` measures it): a bill with five medicines took
  one second, and the app stood still for 0.8 of it. The direct way
  (`data/direct_transactions.dart`) takes 0.2 seconds and never stands still.
