import 'package:biconcept/data/incoming_share.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('PDF shares can recover and compare', () {
    const file = IncomingShareFile(path: '/tmp/quote.pdf', name: 'Villa.pdf', mime: 'application/pdf');
    expect(file.isPdf, isTrue);
    expect(file.canRecover, isTrue);
    expect(file.canCompare, isTrue);
  });

  test('Excel and Word shares compare but do not recover', () {
    const excel = IncomingShareFile(
      path: '/tmp/a.xlsx',
      name: 'competitor.xlsx',
      mime: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    );
    const word = IncomingShareFile(path: '/tmp/a.docx', name: 'scope.docx');
    expect(excel.canCompare, isTrue);
    expect(excel.canRecover, isFalse);
    expect(word.canCompare, isTrue);
    expect(word.canRecover, isFalse);
  });

  test('fromMap ignores empty paths', () {
    expect(IncomingShareFile.fromMap({'name': 'a.pdf'}), isNull);
    expect(IncomingShareFile.fromMap({'path': '/tmp/a.pdf', 'name': 'a.pdf'})?.name, 'a.pdf');
  });
}
