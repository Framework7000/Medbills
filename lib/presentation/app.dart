import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../data/auth_service.dart';
import '../state/appearance.dart';
import '../state/providers.dart';
import 'home_shell.dart';
import 'login_screen.dart';
import 'theme.dart';
import 'widgets/common.dart';

class MedBillsApp extends ConsumerWidget {
  const MedBillsApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = ref.watch(appearanceProvider);
    // A new colour theme repaints every screen (many read the brand colour
    // directly), so the app is rebuilt fresh with it — cross-faded, and
    // back on the same section (see homeTabProvider).
    return AnimatedSwitcher(
      duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 350),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      child: MaterialApp(
        key: ValueKey(look.palette),
        title: 'MedBills',
        debugShowCheckedModeBanner: false,
        theme: buildThemeFor(look.palette),
        builder: (context, child) {
          final media = MediaQuery.of(context);
          return MediaQuery(
            data: media.copyWith(textScaler: TextScaler.linear(media.textScaler.scale(1) * look.textSize.scale)),
            child: child!,
          );
        },
        home: const AuthGate(),
      ),
    );
  }
}

class AuthGate extends ConsumerWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    return session.when(
      loading: () => const _Opening(),
      error: (e, _) => Scaffold(body: ErrorPanel(message: friendlyError(e))),
      data: (state) => switch (state) {
        SessionLoading() => const _Opening(),
        SignedOut() => const LoginScreen(),
        NoStoreAccess(:final email) => NoAccessScreen(email: email),
        SignedIn() => const HomeShell(),
      },
    );
  }
}

/// While the app finds out who is signed in.
class _Opening extends StatelessWidget {
  const _Opening();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: FadeSlideIn(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(PhosphorIconsBold.firstAidKit, size: 48, color: AppColors.primary),
            const SizedBox(height: Space.s),
            Text('MedBills', style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: AppColors.primary)),
            const SizedBox(height: Space.xl),
            const ButtonSpinner(),
          ]),
        ),
      ),
    );
  }
}
