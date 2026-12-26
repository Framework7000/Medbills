// The real app against local Firebase emulators only (project "demo-…" can never reach a live store).
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nuskha_pms/data/direct_transactions.dart';
import 'package:nuskha_pms/presentation/app.dart';
import 'package:nuskha_pms/presentation/scenery/scenery.dart';
import 'package:nuskha_pms/state/appearance.dart';
import 'package:nuskha_pms/state/providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final look = await AppearanceNotifier.load();
  SceneClock.instance.start();
  await Firebase.initializeApp(
    options: const FirebaseOptions(apiKey: 'fake', appId: '1:1:web:1', messagingSenderId: '1', projectId: 'demo-medbills'),
  );
  FirebaseFirestore.instance.useFirestoreEmulator('127.0.0.1', 8080);
  await FirebaseAuth.instance.useAuthEmulator('127.0.0.1', 9099);
  runApp(ProviderScope(overrides: [
    cloudModeProvider.overrideWithValue(true),
    if (const bool.fromEnvironment('DIRECT'))
      directTransactionsProvider.overrideWithValue(DirectTransactions(
        project: 'demo-medbills',
        host: Uri.parse('http://127.0.0.1:8080'),
        token: (fresh) async => FirebaseAuth.instance.currentUser?.getIdToken(fresh),
      )),
    appearanceProvider.overrideWith((ref) => AppearanceNotifier(look)),
  ], child: const MedBillsApp()));
}
