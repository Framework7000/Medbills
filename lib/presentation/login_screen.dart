import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/appearance.dart';
import '../state/providers.dart';
import 'scenery/festive.dart';
import 'scenery/scene_page.dart';
import 'theme.dart';
import 'widgets/brand_mark.dart';
import 'widgets/common.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authServiceProvider).signIn(_email.text, _password.text);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: ref.watch(placeProvider) == null ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light,
        child: ScenePage(
          words: 1,
          answers: false,
          inset: MediaQuery.paddingOf(context).top,
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(Space.xl),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 400),
                  child: SlideIn(
                    child: SnowCapped(
                      inset: 14,
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(Space.xl),
                          child: Form(
                            key: _formKey,
                            child: AutofillGroup(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Center(child: BrandMark(size: 56, color: AppColors.primary)),
                                  const SizedBox(height: Space.s),
                                  Text('MedBills', textAlign: TextAlign.center, style: text.headlineSmall?.copyWith(color: AppColors.primary)),
                                  Text('Sign in to your store', textAlign: TextAlign.center,
                                      style: text.bodyMedium?.copyWith(color: AppColors.muted)),
                                  const SizedBox(height: Space.xl),
                                  TextFormField(
                                    controller: _email,
                                    decoration: const InputDecoration(labelText: 'Email', prefixIcon: Icon(PhosphorIconsBold.envelopeSimple)),
                                    keyboardType: TextInputType.emailAddress,
                                    autofillHints: const [AutofillHints.username, AutofillHints.email],
                                    autocorrect: false,
                                    textInputAction: TextInputAction.next,
                                    validator: (v) => (v == null || !v.contains('@')) ? 'Enter your email' : null,
                                  ),
                                  const SizedBox(height: Space.m),
                                  TextFormField(
                                    controller: _password,
                                    obscureText: _obscure,
                                    decoration: InputDecoration(
                                      labelText: 'Password',
                                      prefixIcon: const Icon(PhosphorIconsBold.lockSimple),
                                      suffixIcon: IconButton(
                                        tooltip: _obscure ? 'Show password' : 'Hide password',
                                        icon: Icon(_obscure ? PhosphorIconsBold.eye : PhosphorIconsBold.eyeSlash),
                                        onPressed: () => setState(() => _obscure = !_obscure),
                                      ),
                                    ),
                                    autofillHints: const [AutofillHints.password],
                                    textInputAction: TextInputAction.done,
                                    onFieldSubmitted: (_) => _submit(),
                                    validator: (v) => (v == null || v.isEmpty) ? 'Enter your password' : null,
                                  ),
                                  if (_error != null) ...[
                                    const SizedBox(height: Space.m),
                                    Text(_error!, style: text.bodyMedium?.copyWith(color: AppColors.danger)),
                                  ],
                                  const SizedBox(height: Space.l),
                                  FilledButton(
                                    onPressed: _busy ? null : _submit,
                                    child: _busy
                                        ? const ButtonSpinner()
                                        : const Text('Sign in'),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class NoAccessScreen extends ConsumerWidget {
  const NoAccessScreen({super.key, required this.email});
  final String email;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: SafeArea(
        child: EmptyState(
          icon: PhosphorIconsBold.prohibit,
          title: 'No store access',
          message: '$email is signed in but isn\'t set up as staff of a store, or the account has been '
              'deactivated. Ask the store owner to add it.',
          action: OutlinedButton(
            onPressed: () => ref.read(authServiceProvider).signOut(),
            child: const Text('Sign out'),
          ),
        ),
      ),
    );
  }
}
