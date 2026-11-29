import 'package:biconcept/util/phone_identity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final directory = [
    CallerDirectoryEntry(
      keys: phoneLookupKeys('+91 81788 69148'),
      name: 'Asha Kumar',
      project: 'Sector 150 villa',
    ),
    CallerDirectoryEntry(
      keys: phoneLookupKeys('011-4000-1200'),
      name: 'Metoph Office',
    ),
  ];

  test('incoming Indian mobile matches a saved client', () {
    final hit = matchCaller('08178869148', directory);
    expect(hit?.name, 'Asha Kumar');
    expect(hit?.project, 'Sector 150 villa');
  });

  test('unknown numbers do not match', () {
    expect(matchCaller('+91 99999 11111', directory), isNull);
    expect(matchCaller('', directory), isNull);
    expect(matchCaller('not-a-number', directory), isNull);
  });

  test('landline last 8 digits still match', () {
    expect(matchCaller('01140001200', directory)?.name, 'Metoph Office');
  });
}
