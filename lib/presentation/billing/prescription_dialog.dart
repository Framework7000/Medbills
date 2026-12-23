import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/sale_invoice.dart';
import '../../domain/services/known_doctors.dart';
import '../../state/providers.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Rule 9: Schedule H1/X sales are blocked until patient and prescriber are
/// recorded. Returns null if the pharmacist backs out (the sale isn't made).
Future<PrescriptionRecord?> showPrescriptionDialog(
  BuildContext context, {
  String patientName = '',
  String patientPhone = '',
  String doctorName = '',
  String doctorRegistrationNumber = '',
}) {
  return showDialog<PrescriptionRecord>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _PrescriptionDialog(
      patientName: patientName,
      patientPhone: patientPhone,
      doctorName: doctorName,
      doctorRegistrationNumber: doctorRegistrationNumber,
    ),
  );
}

class _PrescriptionDialog extends ConsumerStatefulWidget {
  const _PrescriptionDialog({
    required this.patientName,
    required this.patientPhone,
    required this.doctorName,
    required this.doctorRegistrationNumber,
  });
  final String patientName;
  final String patientPhone;
  final String doctorName;
  final String doctorRegistrationNumber;

  @override
  ConsumerState<_PrescriptionDialog> createState() => _PrescriptionDialogState();
}

class _PrescriptionDialogState extends ConsumerState<_PrescriptionDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _patient = TextEditingController(text: widget.patientName);
  late final _phone = TextEditingController(text: widget.patientPhone);
  late final _doctor = TextEditingController(text: widget.doctorName);
  late final _registration = TextEditingController(text: widget.doctorRegistrationNumber);
  final _doctorFocus = FocusNode();

  /// The doctor picked from the list, whose number was filled in.
  Doctor? _picked;

  @override
  void initState() {
    super.initState();
    _doctor.addListener(_doctorTyped);
  }

  /// Another name than the one picked: that doctor's number goes too, so it
  /// can never end up beside someone else's name in the register.
  void _doctorTyped() {
    final picked = _picked;
    if (picked == null || _doctor.text.trim() == picked.name) return;
    if (_registration.text == picked.registration) _registration.clear();
    _picked = null;
  }

  @override
  void dispose() {
    for (final c in [_patient, _phone, _doctor, _registration]) {
      c.dispose();
    }
    _doctorFocus.dispose();
    super.dispose();
  }

  String? _required(String? v) => (v == null || v.trim().isEmpty) ? 'Required' : null;

  @override
  Widget build(BuildContext context) {
    // Doctors on earlier prescriptions, offered while the name is typed.
    final doctors = ref.watch(knownDoctorsProvider);
    return AlertDialog(
      title: const Text('Schedule H1 register entry'),
      content: DialogBody(
        child: Form(
          key: _formKey,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(
              'This bill contains a Schedule H1/X medicine. Record the patient and prescribing doctor '
              'before dispensing — this entry is kept for 3 years.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: AppColors.muted),
            ),
            const SizedBox(height: Space.l),
            TextFormField(
              controller: _patient,
              decoration: const InputDecoration(labelText: 'Patient name'),
              textCapitalization: TextCapitalization.words,
              validator: _required,
            ),
            const SizedBox(height: Space.m),
            TextFormField(
              controller: _phone,
              decoration: const InputDecoration(labelText: 'Patient mobile'),
              keyboardType: TextInputType.phone,
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]')), LengthLimitingTextInputFormatter(15)],
              validator: (v) {
                final digits = (v ?? '').replaceAll(RegExp(r'\D'), '');
                return digits.length < 10 ? 'Enter a 10-digit mobile number' : null;
              },
            ),
            const SizedBox(height: Space.m),
            RawAutocomplete<Doctor>(
              textEditingController: _doctor,
              focusNode: _doctorFocus,
              displayStringForOption: (d) => d.name,
              optionsBuilder: (typed) =>
                  _picked != null ? const [] : KnownDoctors.matching(doctors, typed.text).take(4),
              onSelected: (d) {
                _picked = d;
                _registration.text = d.registration;
              },
              fieldViewBuilder: (context, controller, focus, submit) => TextFormField(
                controller: controller,
                focusNode: focus,
                decoration: const InputDecoration(labelText: 'Doctor name'),
                textCapitalization: TextCapitalization.words,
                validator: _required,
                onFieldSubmitted: (_) => submit(),
              ),
              optionsViewBuilder: (context, pick, options) => _DoctorOptions(options: options.toList(), onPick: pick),
            ),
            const SizedBox(height: Space.m),
            TextFormField(
              controller: _registration,
              decoration: const InputDecoration(labelText: 'Doctor registration no.'),
              textCapitalization: TextCapitalization.characters,
              validator: _required,
            ),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Back to bill')),
        FilledButton(
          onPressed: () {
            if (!_formKey.currentState!.validate()) return;
            Navigator.pop(
              context,
              PrescriptionRecord(
                patientName: _patient.text.trim(),
                patientPhone: _phone.text.trim(),
                doctorName: _doctor.text.trim(),
                doctorRegistrationNumber: _registration.text.trim().toUpperCase(),
              ),
            );
          },
          child: const Text('Save & continue'),
        ),
      ],
    );
  }
}

/// Under the doctor's name: who wrote before, with the registration number.
class _DoctorOptions extends StatelessWidget {
  const _DoctorOptions({required this.options, required this.onPick});
  final List<Doctor> options;
  final ValueChanged<Doctor> onPick;

  @override
  Widget build(BuildContext context) {
    final marked = AutocompleteHighlightedOption.of(context);
    return Align(
      alignment: Alignment.topLeft,
      child: Padding(
        padding: const EdgeInsets.only(top: Space.xs),
        child: Material(
          color: AppColors.surface,
          elevation: 6,
          shadowColor: const Color(0x33000000),
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final (i, d) in options.indexed)
              ListTile(
                dense: true,
                selected: i == marked,
                selectedColor: Theme.of(context).colorScheme.onSurface,
                selectedTileColor: AppColors.primaryContainer.withValues(alpha: 0.45),
                title: Text(d.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(d.registration, maxLines: 1, overflow: TextOverflow.ellipsis),
                onTap: () => onPick(d),
              ),
          ]),
        ),
      ),
    );
  }
}
