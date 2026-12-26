import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../data/auth_service.dart';
import '../state/appearance.dart';
import '../state/providers.dart';
import 'home_shell.dart';
import 'login_screen.dart';
import 'scenery/scene_page.dart';
import 'theme.dart';
import 'widgets/common.dart';
import 'widgets/speed_guard.dart';
import 'widgets/warm_up.dart';

class MedBillsApp extends ConsumerStatefulWidget {
  const MedBillsApp({super.key});

  @override
  ConsumerState<MedBillsApp> createState() => _MedBillsAppState();
}

class _MedBillsAppState extends ConsumerState<MedBillsApp> with SingleTickerProviderStateMixin {
  final _screen = GlobalKey();
  late final _fade = AnimationController(vsync: this, duration: const Duration(milliseconds: 450));

  /// The screen as it was before a new theme, fading out over it.
  ui.Image? _before;

  @override
  void initState() {
    super.initState();
    SpeedGuard.instance.slow.addListener(_slow);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) WarmUp.instance.start(context);
    });
  }

  void _slow() => setState(() {});

  @override
  void dispose() {
    SpeedGuard.instance.slow.removeListener(_slow);
    _fade.dispose();
    _before?.dispose();
    super.dispose();
  }

  /// Many widgets read the brand colours directly, so a new theme builds
  /// every one of them again. It is done in place: the open page, what is
  /// typed on it and how far a list is scrolled all stay as they are.
  void _newTheme() {
    if (!reduceMotion(context)) {
      try {
        final shown = _screen.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = shown.toImageSync(pixelRatio: View.of(context).devicePixelRatio);
        _before?.dispose();
        _before = image;
        _fade.forward(from: 0).whenComplete(() {
          if (!mounted) return;
          setState(() {
            _before?.dispose();
            _before = null;
          });
        });
      } catch (_) {
        // Nothing was on the screen yet: the new theme is simply there.
      }
    }
    void again(Element element) {
      element.markNeedsBuild();
      if (element is RenderObjectElement) element.renderObject.markNeedsPaint();
      element.visitChildren(again);
    }

    (context as Element).visitChildren(again);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(appearanceProvider.select((a) => a.palette), (_, _) => _newTheme());
    final look = ref.watch(appearanceProvider);
    return Stack(textDirection: TextDirection.ltr, fit: StackFit.expand, children: [
      RepaintBoundary(
        key: _screen,
        child: MaterialApp(
          title: 'MedBills',
          debugShowCheckedModeBanner: false,
          theme: buildThemeFor(look.palette),
          themeAnimationStyle: AnimationStyle.noAnimation,
          builder: (context, child) {
            final media = MediaQuery.of(context);
            return MediaQuery(
              data: media.copyWith(
                textScaler: TextScaler.linear(media.textScaler.scale(1) * look.textSize.scale),
                // On a slow device nothing moves: see [reduceMotion].
                disableAnimations: media.disableAnimations || SpeedGuard.instance.slow.value,
              ),
              child: child!,
            );
          },
          home: const AuthGate(),
        ),
      ),
      if (_before != null)
        IgnorePointer(
          child: FadeTransition(
            opacity: Tween(begin: 1.0, end: 0.0).animate(CurvedAnimation(parent: _fade, curve: Curves.easeInOutCubic)),
            child: RawImage(image: _before, fit: BoxFit.fill),
          ),
        ),
    ]);
  }
}

class AuthGate extends ConsumerWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final page = session.when<Widget>(
      loading: () => const _Opening(),
      error: (e, _) => Scaffold(body: ErrorPanel(message: friendlyError(e))),
      data: (state) => switch (state) {
        SessionLoading() => const _Opening(),
        SignedOut() => const LoginScreen(),
        NoStoreAccess(:final email) => NoAccessScreen(email: email),
        SignedIn() => const HomeShell(),
      },
    );
    // Signing in (or out) leads over softly instead of flashing.
    return ColoredBox(
      color: AppColors.scaffold,
      child: page,
    );
  }
}

/// While the app finds out who is signed in.
class _Opening extends ConsumerWidget {
  const _Opening();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inPlace = ref.watch(placeProvider) != null;
    final ink = inPlace ? Colors.white : AppColors.primary;
    return Scaffold(
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: inPlace ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        child: ScenePage(
          words: 1,
          answers: false,
          moves: false,
          inset: MediaQuery.paddingOf(context).top,
          child: Align(
            alignment: Alignment(0, inPlace ? -0.4 : 0),
            child: SlideIn(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(PhosphorIconsBold.firstAidKit, size: 48, color: ink),
                const SizedBox(height: Space.s),
                Text('MedBills', style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: ink)),
                const SizedBox(height: Space.xl),
                SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: ink)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
