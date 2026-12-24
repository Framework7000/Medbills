import 'package:cloud_firestore/cloud_firestore.dart' show FirebaseException;
import 'package:flutter_test/flutter_test.dart';
import 'package:nuskha_pms/data/pharmacy_repository.dart';
import 'package:nuskha_pms/presentation/widgets/common.dart';

void main() {
  test('no internet reads the same however the error comes', () {
    final plain = friendlyError(FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'));
    expect(plain, contains('Check the internet'));
    expect(friendlyError(Exception('Error: Dart exception: [cloud_firestore/unavailable] Connection failed.')), plain);
  });

  test('only a real refusal counts as one: anything else may have been saved', () {
    expect(wasRefused(FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied')), isTrue);
    expect(wasRefused(Exception('[cloud_firestore/permission-denied] Missing permissions.')), isTrue);
    expect(wasRefused(const OperationException(['Already cancelled.'])), isTrue);
    expect(wasRefused(FirebaseException(plugin: 'cloud_firestore', code: 'unavailable')), isFalse);
    expect(wasRefused(Exception('[cloud_firestore/unavailable] Connection failed.')), isFalse);
    expect(friendlyError(Exception('Something odd')), 'Something odd');
  });
}
