import 'package:flutter_test/flutter_test.dart';
import 'package:nuskha_pms/domain/services/medicine_form.dart';

void main() {
  test('the kind of medicine is told from its name and pack', () {
    expect(medicineFormOf('Dolo 650 Tablet', 'Strip of 15'), MedicineForm.tablet);
    expect(medicineFormOf('Alex Syrup', '100ml Bottle'), MedicineForm.liquid);
    expect(medicineFormOf('Calpol', 'bottle of 60 ml Suspension'), MedicineForm.liquid);
    expect(medicineFormOf('Candibiotic Ear Drops', '5ml'), MedicineForm.drops);
    expect(medicineFormOf('Neosporin Eye Oint', '5GM'), MedicineForm.topical, reason: 'an eye ointment is an ointment');
    expect(medicineFormOf('Betadine Ointment', 'Tube 20g'), MedicineForm.topical);
    expect(medicineFormOf('Entromax Respules', ''), MedicineForm.inhaler);
    expect(medicineFormOf('Monocef 1g Injection', 'Vial'), MedicineForm.injection);
    expect(medicineFormOf('Band-Aid Strips', 'Box of 20'), MedicineForm.device, reason: 'not a strip of tablets');
    expect(medicineFormOf('Electral', 'Sachet 21.8g'), MedicineForm.tablet);
    expect(medicineFormOf('Something', ''), MedicineForm.other);
  });
}
