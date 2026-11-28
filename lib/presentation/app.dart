import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(body: ErrorPanel(message: friendlyError(e))),
      data: (state) => switch (state) {
        SessionLoading() => const Scaffold(body: Center(child: CircularProgressIndicator())),
        SignedOut() => const LoginScreen(),
        NoStoreAccess(:final email) => NoAccessScreen(email: email),
        SignedIn() => const HomeShell(),
      },
    );
  }
}
