import 'dart:io';

import 'package:biconcept/export/estimate_pdf_recovery.dart';
import 'package:biconcept/export/pdf_content_text.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Anuj quotation PDF reading order includes client, table, and GST', () {
    final file = File('test/fixtures/estimate_ANUJ_22-11-2026.pdf');
    expect(file.existsSync(), isTrue);
    final bytes = file.readAsBytesSync();
    expect(readEstimateRecoveryPayload(bytes), isNull);
    final text = extractPdfReadingText(bytes);
    expect(text.toUpperCase(), contains('CLIENT:'));
    expect(text.toUpperCase(), contains('ANUJ'));
    expect(text.toUpperCase(), contains('WAVE ONE'));
    expect(text.toUpperCase(), contains('S.NO'));
    expect(text.toUpperCase(), contains('GST 18%'));
    expect(text.toUpperCase(), contains('OTHER TERMS AND CONDITIONS'));
  });
}
