/// What kind of thing a medicine is, from its name and pack ("DOLO 650
/// TAB", "bottle of 60 ml Syrup", "Respules"): used for the small icon next
/// to it everywhere.
enum MedicineForm { tablet, liquid, drops, injection, topical, inhaler, device, other }

MedicineForm medicineFormOf(String name, String packLabel) => _known['$name\n$packLabel'] ??= _formOf(name, packLabel);

/// Every row of every list asks for it: each medicine is looked at once.
final _known = <String, MedicineForm>{};

MedicineForm _formOf(String name, String packLabel) {
  final t = ' ${'$name $packLabel'.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]+'), ' ')} ';
  bool any(List<String> words) => words.any((w) => t.contains(' $w '));
  if (any(['INJ', 'INJECTION', 'VIAL', 'AMP', 'AMPOULE', 'PFS', 'IV', 'INFUSION'])) return MedicineForm.injection;
  if (any(['INHALER', 'ROTACAP', 'ROTACAPS', 'RESPULE', 'RESPULES', 'SPRAY', 'NEBULISER', 'NEBULIZER', 'MDI'])) {
    return MedicineForm.inhaler;
  }
  if (any(['DROP', 'DROPS'])) return MedicineForm.drops;
  if (any(['CREAM', 'GEL', 'OINT', 'OINTMENT', 'LOTION', 'TUBE', 'SOAP', 'SHAMPOO', 'DUSTING', 'BALM', 'CLEANSER'])) {
    return MedicineForm.topical;
  }
  if (any(['EYE', 'EAR', 'NASAL'])) return MedicineForm.drops;
  if (any(['SYRUP', 'SYP', 'SUSP', 'SUSPENSION', 'LIQUID', 'SOLUTION', 'SOL', 'TONIC', 'ELIXIR', 'BOTTLE', 'ML'])) {
    return MedicineForm.liquid;
  }
  if (any(['BANDAGE', 'BAND', 'GAUZE', 'COTTON', 'CREPE', 'MASK', 'GLOVE', 'GLOVES', 'DIAPER', 'PAD', 'PADS',
    'THERMOMETER', 'SYRINGE', 'NEEDLE', 'KIT', 'DRESSING', 'PLASTER'])) {
    return MedicineForm.device;
  }
  if (any(['TAB', 'TABS', 'TABLET', 'TABLETS', 'CAP', 'CAPS', 'CAPSULE', 'CAPSULES', 'STRIP', 'SACHET', 'MG'])) {
    return MedicineForm.tablet;
  }
  return MedicineForm.other;
}
