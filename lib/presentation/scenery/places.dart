import '../../state/appearance.dart';
import 'art.dart';
import 'christmas.dart';
import 'forest.dart';
import 'light.dart';
import 'ocean.dart';
import 'reef.dart';
import 'space.dart';

export '../../state/appearance.dart' show Place;

final _kept = <(Place, SceneSpec), SceneArt>{};

extension PlaceArt on Place {
  /// The sky where words stand, through the day.
  Tints get words => switch (this) {
        Place.forest => ForestArt.words,
        Place.ocean => OceanArt.words,
        Place.underwater => ReefArt.words,
        Place.space => SpaceArt.words,
        Place.christmas => ChristmasArt.words,
      };

  /// The drawing for one size, made once and kept (a few sizes at a time).
  SceneArt art(SceneSpec spec) {
    final key = (this, spec);
    final art = _kept.remove(key) ??
        switch (this) {
          Place.forest => ForestArt(spec),
          Place.ocean => OceanArt(spec),
          Place.underwater => ReefArt(spec),
          Place.space => SpaceArt(spec),
          Place.christmas => ChristmasArt(spec),
        };
    _kept[key] = art;
    if (_kept.length > 12) _kept.remove(_kept.keys.first);
    return art;
  }
}
