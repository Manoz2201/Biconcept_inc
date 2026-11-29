import 'package:flutter/foundation.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../data/comparative_estimate.dart';
import '../models/estimate_document.dart';
import '../util/format.dart';
import '../util/save_export.dart';
import 'quotation_layout.dart';

class ComparativeEstimatePdf {
  static const _ink = PdfColor.fromInt(0xFF111111);
  static const _muted = PdfColor.fromInt(0xFF6B6B6B);
  static const _line = PdfColor.fromInt(0xFFE6E6E6);
  static const _head = PdfColor.fromInt(0xFF111111);
  static const _row = PdfColor.fromInt(0xFFF7F7F7);
  static const _high = PdfColor.fromInt(0xFFB42318);
  static const _low = PdfColor.fromInt(0xFF027A48);
  static const _mark = PdfColor.fromInt(0xFF2EC4B6);

  static String fileName(EstimateDraft draft) {
    final stem = estimateExportStem(draft.client, draft.familyId, quotationDate(draft.date));
    return 'compare_$stem.pdf';
  }

  Future<String> export({
    required EstimateDraft draft,
    required ComparativeEstimate comparative,
  }) async {
    final bytes = await buildBytes(draft: draft, comparative: comparative);
    return saveAndOpenExport(
      bytes: bytes,
      filename: fileName(draft),
      mime: 'application/pdf',
    );
  }

  Future<Uint8List> buildBytes({
    required EstimateDraft draft,
    required ComparativeEstimate comparative,
  }) async {
    final doc = pw.Document(
      title: 'Comparative estimate - ${draft.client}',
      author: draft.brand,
    );
    doc.addPage(
      pw.MultiPage(
        pageTheme: pw.PageTheme(
          pageFormat: PdfPageFormat.a4.landscape,
          margin: const pw.EdgeInsets.fromLTRB(28, 28, 28, 28),
          theme: pw.ThemeData.withFont(
            base: pw.Font.helvetica(),
            bold: pw.Font.helveticaBold(),
          ),
        ),
        footer: (context) => pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              'Tick Keep ours or Use competitor on each row, then save this PDF.',
              style: const pw.TextStyle(color: _muted, fontSize: 8),
            ),
            pw.Text(
              'Page ${context.pageNumber} of ${context.pagesCount}',
              style: const pw.TextStyle(color: _muted, fontSize: 8),
            ),
          ],
        ),
        build: (context) => [
          _cover(draft, comparative),
          pw.SizedBox(height: 16),
          _toc(),
          pw.SizedBox(height: 18),
          _sectionTitle('summary', 'Summary'),
          pw.SizedBox(height: 6),
          pw.Text(comparative.summary, style: const pw.TextStyle(fontSize: 10, lineSpacing: 2, color: _ink)),
          if (comparative.recommendations.isNotEmpty) ...[
            pw.SizedBox(height: 10),
            pw.Text('Recommendations', style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 4),
            for (final item in comparative.recommendations)
              pw.Bullet(text: item, style: const pw.TextStyle(fontSize: 9.5, color: _ink)),
          ],
          pw.SizedBox(height: 16),
          _sectionTitle('lines', 'Line-by-line comparison'),
          pw.SizedBox(height: 8),
          _table(comparative),
          pw.SizedBox(height: 16),
          _sectionTitle('review', 'Reviewer notes'),
          pw.SizedBox(height: 6),
          pw.Text(
            'Use the checkboxes above while walking the client through this comparison. Add notes here:',
            style: const pw.TextStyle(fontSize: 9, color: _muted),
          ),
          pw.SizedBox(height: 6),
          pw.Container(
            width: double.infinity,
            height: 52,
            padding: const pw.EdgeInsets.all(6),
            decoration: pw.BoxDecoration(border: pw.Border.all(color: _line)),
            child: pw.TextField(name: 'reviewer_notes', maxLength: 800, value: ''),
          ),
        ],
      ),
    );
    return doc.save();
  }

  pw.Widget _cover(EstimateDraft draft, ComparativeEstimate comparative) {
    final delta = comparative.delta;
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Outline(
          name: 'cover',
          title: 'Cover',
          child: pw.Text('COMPARATIVE ESTIMATE', style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
        ),
        pw.SizedBox(height: 4),
        pw.Text(
          [
            if (draft.client.isNotEmpty) draft.client,
            if (draft.project.isNotEmpty) draft.project,
            estimateDisplayCode(draft),
          ].join('  ·  '),
          style: const pw.TextStyle(color: _muted, fontSize: 10),
        ),
        pw.SizedBox(height: 4),
        pw.Text(
          [
            'Competitor file: ${comparative.fileName}',
            if (comparative.fromGemini) 'Read by Gemini${comparative.model.isEmpty ? '' : ' (${comparative.model})'}',
            if (comparative.pageCount > 0) '${comparative.pageCount} page images',
          ].join('  ·  '),
          style: const pw.TextStyle(color: _muted, fontSize: 9),
        ),
        pw.SizedBox(height: 12),
        pw.Row(
          children: [
            _kpi('Our total', _rs(comparative.ourTotal)),
            pw.SizedBox(width: 10),
            _kpi('Competitor total', _rs(comparative.theirTotal)),
            pw.SizedBox(width: 10),
            _kpi(
              delta >= 0 ? 'We are higher by' : 'We are lower by',
              _rs(delta.abs()),
              accent: delta > 0 ? _high : _low,
            ),
            pw.SizedBox(width: 10),
            _kpi('Rows', '${comparative.rows.length}'),
          ],
        ),
      ],
    );
  }

  pw.Widget _toc() {
    pw.Widget item(String dest, String label) {
      return pw.Padding(
        padding: const pw.EdgeInsets.only(right: 16, bottom: 4),
        child: pw.Link(
          destination: dest,
          child: pw.Text(label, style: const pw.TextStyle(color: PdfColor.fromInt(0xFF0B6E4F), fontSize: 10)),
        ),
      );
    }

    return pw.Row(
      children: [
        item('summary', 'Summary'),
        item('lines', 'Line comparison'),
        item('review', 'Reviewer notes'),
      ],
    );
  }

  pw.Widget _sectionTitle(String name, String title) {
    return pw.Outline(
      name: name,
      title: title,
      child: pw.Container(
        width: double.infinity,
        padding: const pw.EdgeInsets.only(bottom: 4),
        decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _ink, width: 1))),
        child: pw.Text(title.toUpperCase(), style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, letterSpacing: 0.6)),
      ),
    );
  }

  pw.Widget _kpi(String label, String value, {PdfColor? accent}) {
    return pw.Expanded(
      child: pw.Container(
        padding: const pw.EdgeInsets.all(10),
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: _line),
          borderRadius: pw.BorderRadius.circular(4),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(label.toUpperCase(), style: const pw.TextStyle(color: _muted, fontSize: 7, letterSpacing: 0.4)),
            pw.SizedBox(height: 4),
            pw.Text(value, style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: accent ?? _ink)),
          ],
        ),
      ),
    );
  }

  pw.Widget _table(ComparativeEstimate comparative) {
    return pw.Table(
      border: pw.TableBorder.all(color: _line, width: 0.4),
      columnWidths: const {
        0: pw.FlexColumnWidth(2.2),
        1: pw.FlexColumnWidth(1.6),
        2: pw.FlexColumnWidth(1.6),
        3: pw.FlexColumnWidth(0.9),
        4: pw.FlexColumnWidth(0.9),
        5: pw.FlexColumnWidth(1.1),
        6: pw.FlexColumnWidth(0.7),
        7: pw.FlexColumnWidth(0.7),
      },
      children: [
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: _head),
          children: [
            _h('Item / spec'),
            _h('Ours'),
            _h('Competitor'),
            _h('Our rate'),
            _h('Their rate'),
            _h('Gap'),
            _h('Keep'),
            _h('Use theirs'),
          ],
        ),
        for (var i = 0; i < comparative.rows.length; i++) _dataRow(comparative.rows[i], i),
      ],
    );
  }

  pw.TableRow _dataRow(ComparativeRow row, int index) {
    return pw.TableRow(
      decoration: pw.BoxDecoration(color: index.isOdd ? _row : PdfColors.white),
      children: [
        _c(
          [
            if (row.workType.isNotEmpty || row.area.isNotEmpty) [row.workType, row.area].where((p) => p.isNotEmpty).join(' · '),
            row.name,
            if (row.ourSpec.isNotEmpty) 'Ours: ${row.ourSpec}',
            if (row.theirSpec.isNotEmpty) 'Theirs: ${row.theirSpec}',
          ].join('\n'),
          size: 7.5,
        ),
        _c(_moneyLine(row.ourQty, row.unit, row.ourAmount)),
        _c(_moneyLine(row.theirQty, row.unit, row.theirAmount)),
        _c(row.ourRate == null ? '—' : indianGrouped(row.ourRate)),
        _c(row.theirRate == null ? '—' : indianGrouped(row.theirRate)),
        _c(row.verdictLabel, color: _verdictColor(row.verdict), size: 7.5),
        pw.Padding(
          padding: const pw.EdgeInsets.all(4),
          child: pw.Center(child: pw.Checkbox(name: 'keep_$index', value: row.verdict != CompareVerdict.extraTheirs)),
        ),
        pw.Padding(
          padding: const pw.EdgeInsets.all(4),
          child: pw.Center(child: pw.Checkbox(name: 'use_$index', value: false)),
        ),
      ],
    );
  }

  pw.Widget _h(String text) {
    return pw.Padding(
      padding: const pw.EdgeInsets.all(5),
      child: pw.Text(text, style: pw.TextStyle(color: PdfColors.white, fontSize: 7.5, fontWeight: pw.FontWeight.bold)),
    );
  }

  pw.Widget _c(String text, {PdfColor? color, double size = 8}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.all(5),
      child: pw.Text(text, style: pw.TextStyle(color: color ?? _ink, fontSize: size)),
    );
  }

  String _moneyLine(double? qty, String unit, double? amount) {
    final parts = <String>[
      if (qty != null) '${formatQty(qty)}${unit.isEmpty ? '' : ' $unit'}',
      if (amount != null && amount > 0) indianGrouped(amount),
    ];
    return parts.isEmpty ? '—' : parts.join('\n');
  }

  String _rs(num value) => 'Rs ${indianGrouped(value)}';

  PdfColor _verdictColor(CompareVerdict verdict) {
    return switch (verdict) {
      CompareVerdict.priceHigh => _high,
      CompareVerdict.priceLow => _low,
      CompareVerdict.extraTheirs || CompareVerdict.missingOurs => _mark,
      _ => _ink,
    };
  }
}
