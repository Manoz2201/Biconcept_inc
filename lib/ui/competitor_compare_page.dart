import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../data/comparative_estimate.dart';
import '../data/competitor_quote.dart';
import '../data/pdf_page_ocr.dart';
import '../data/settings_store.dart';
import '../export/comparative_estimate_pdf.dart';
import '../models/estimate_document.dart';
import '../models/estimate_models.dart';
import '../theme/app_theme.dart';
import '../util/format.dart';

Future<void> compareWithCompetitorQuote(
  BuildContext context, {
  required EstimateDraft draft,
  required EstimateCatalog catalog,
}) async {
  final picked = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: const ['pdf', 'docx', 'xlsx', 'xls', 'csv', 'doc'],
    withData: true,
  );
  if (!context.mounted) return;
  if (picked == null || picked.files.isEmpty) return;
  final file = picked.files.first;
  var bytes = file.bytes;
  if ((bytes == null || bytes.isEmpty) && !kIsWeb && file.path != null) {
    bytes = await File(file.path!).readAsBytes();
  }
  if (!context.mounted) return;
  if (bytes == null || bytes.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Could not read that file.')),
    );
    return;
  }

  final status = ValueNotifier('Opening competitor quote…');
  var dialogOpen = true;
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      content: ValueListenableBuilder<String>(
        valueListenable: status,
        builder: (context, text, _) {
          return Row(
            children: [
              const SizedBox(
                width: 28,
                height: 28,
                child: CircularProgressIndicator(strokeWidth: 3),
              ),
              const SizedBox(width: 16),
              Expanded(child: Text(text)),
            ],
          );
        },
      ),
    ),
  );
  void closeDialog() {
    if (!dialogOpen) return;
    dialogOpen = false;
    if (context.mounted) Navigator.pop(context);
  }

  try {
    final gemini = await SettingsStore().loadGemini();
    final parsed = await CompetitorQuoteParser().parseAsync(
      bytes: bytes,
      fileName: file.name,
      catalog: catalog,
      onProgress: (message) {
        if (dialogOpen) status.value = message;
      },
      readPdfPages: gemini.isConfigured
          ? null
          : (pdfBytes, onProgress) => readPdfPagesAsQuoteText(
                pdfBytes: pdfBytes,
                onProgress: onProgress,
              ),
    );
    if (parsed.items.isEmpty && !gemini.isConfigured) {
      closeDialog();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No readable line items found. Add a Gemini API key in Settings so pages can be read as images, or upload Excel / Word.',
          ),
        ),
      );
      return;
    }
    if (dialogOpen) status.value = 'Building the comparative estimate…';
    final comparative = await ComparativeEstimateAgent().run(
      ours: draft,
      parsed: parsed,
      fileName: file.name,
      fileBytes: bytes,
      catalog: catalog,
      onProgress: (message) {
        if (dialogOpen) status.value = message;
      },
    );
    final report = CompetitorCompare().compare(
      ours: draft,
      theirs: parsed.items,
      fileName: file.name,
      catalog: catalog,
      fromPageImages: parsed.fromPageImages || comparative.pageCount > 0,
      pageCount: parsed.pageCount > 0 ? parsed.pageCount : comparative.pageCount,
    );
    closeDialog();
    if (!context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CompetitorComparePage(
          draft: draft,
          report: report,
          comparative: comparative,
        ),
      ),
    );
  } catch (error) {
    closeDialog();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
  } finally {
    status.dispose();
  }
}

enum _CompareFilter { all, price, spec, missing, extra }

class CompetitorComparePage extends StatefulWidget {
  const CompetitorComparePage({
    super.key,
    required this.draft,
    required this.report,
    required this.comparative,
  });

  final EstimateDraft draft;
  final CompetitorCompareReport report;
  final ComparativeEstimate comparative;

  @override
  State<CompetitorComparePage> createState() => _CompetitorComparePageState();
}

class _CompetitorComparePageState extends State<CompetitorComparePage> {
  _CompareFilter _filter = _CompareFilter.all;
  var _exporting = false;

  ComparativeEstimate get comparative => widget.comparative;

  List<ComparativeRow> get _rows {
    return [
      for (final row in comparative.rows)
        if (_filter == _CompareFilter.all ||
            (_filter == _CompareFilter.price &&
                (row.verdict == CompareVerdict.priceHigh || row.verdict == CompareVerdict.priceLow)) ||
            (_filter == _CompareFilter.spec && row.verdict == CompareVerdict.specDiff) ||
            (_filter == _CompareFilter.missing && row.verdict == CompareVerdict.missingOurs) ||
            (_filter == _CompareFilter.extra && row.verdict == CompareVerdict.extraTheirs))
          row,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < AppBreakpoints.compact;
    final delta = comparative.delta;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Comparative estimate'),
        actions: [
          TextButton.icon(
            onPressed: _exporting ? null : _exportPdf,
            icon: _exporting
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.picture_as_pdf_outlined),
            label: Text(_exporting ? 'Exporting…' : 'Interactive PDF'),
          ),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 16, 16, compact ? AppBreakpoints.navClearance : 32),
        children: [
          Text(
            widget.draft.project.isEmpty ? widget.draft.client : '${widget.draft.client} · ${widget.draft.project}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(
            [
              'Compared with ${comparative.fileName}',
              if (comparative.fromGemini) 'Gemini ${comparative.model.isEmpty ? 'Flash' : comparative.model}',
              if (comparative.pageCount > 0) '${comparative.pageCount} pages as images',
            ].join(' · '),
            style: TextStyle(color: AppColors.muted),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _metric('Ours', inr(comparative.ourTotal)),
              _metric('Competitor', inr(comparative.theirTotal)),
              _metric(delta >= 0 ? 'We are higher' : 'We are lower', inr(delta.abs()), color: delta > 0 ? AppColors.down : AppColors.up),
            ],
          ),
          const SizedBox(height: 16),
          Text(comparative.summary, style: const TextStyle(height: 1.45)),
          if (comparative.recommendations.isNotEmpty) ...[
            const SizedBox(height: 12),
            for (final item in comparative.recommendations)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.chevron_right, size: 18, color: AppColors.primary),
                    const SizedBox(width: 4),
                    Expanded(child: Text(item, style: TextStyle(color: AppColors.muted, height: 1.35))),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _filterChip(_CompareFilter.all, 'All (${comparative.rows.length})'),
              _filterChip(_CompareFilter.price, 'Price (${comparative.priceCount})'),
              _filterChip(_CompareFilter.spec, 'Spec (${comparative.specCount})'),
              _filterChip(_CompareFilter.missing, 'Only ours (${comparative.missingCount})'),
              _filterChip(_CompareFilter.extra, 'Only competitor (${comparative.extraCount})'),
            ],
          ),
          const SizedBox(height: 12),
          if (_rows.isEmpty)
            Text('No rows in this filter.', style: TextStyle(color: AppColors.muted))
          else
            for (final row in _rows) _rowCard(row),
        ],
      ),
    );
  }

  Widget _metric(String label, String value, {Color? color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.cardHover,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label.toUpperCase(), style: TextStyle(color: AppColors.muted, fontSize: 11, letterSpacing: 0.6)),
          const SizedBox(height: 4),
          Text(value, style: TextStyle(fontWeight: FontWeight.w700, color: color)),
        ],
      ),
    );
  }

  Widget _filterChip(_CompareFilter value, String label) {
    return FilterChip(
      label: Text(label),
      selected: _filter == value,
      onSelected: (_) => setState(() => _filter = value),
      visualDensity: VisualDensity.compact,
    );
  }

  Widget _rowCard(ComparativeRow row) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 16),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        leading: Icon(_icon(row.verdict), color: _color(row.verdict)),
        title: Text(row.name),
        subtitle: Text(
          [
            if (row.workType.isNotEmpty) row.workType,
            if (row.area.isNotEmpty) row.area,
            row.verdictLabel,
          ].join(' · '),
        ),
        children: [
          _pair('Specification', row.ourSpec, row.theirSpec),
          _pair(
            'Quantity',
            row.ourQty == null ? '—' : '${formatQty(row.ourQty)}${row.unit.isEmpty ? '' : ' ${row.unit}'}',
            row.theirQty == null ? '—' : '${formatQty(row.theirQty)}${row.unit.isEmpty ? '' : ' ${row.unit}'}',
          ),
          _pair(
            'Rate',
            row.ourRate == null ? '—' : inr(row.ourRate),
            row.theirRate == null ? '—' : inr(row.theirRate),
          ),
          _pair(
            'Amount',
            row.ourAmount == null ? '—' : inr(row.ourAmount),
            row.theirAmount == null ? '—' : inr(row.theirAmount),
          ),
          if (row.note.isNotEmpty) ...[
            const SizedBox(height: 8),
            Align(alignment: Alignment.centerLeft, child: Text(row.note, style: TextStyle(color: AppColors.muted, height: 1.35))),
          ],
        ],
      ),
    );
  }

  Widget _pair(String label, String ours, String theirs) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 88, child: Text(label, style: TextStyle(color: AppColors.muted, fontSize: 12))),
          Expanded(child: Text(ours.isEmpty ? '—' : ours)),
          Expanded(child: Text(theirs.isEmpty ? '—' : theirs, textAlign: TextAlign.right)),
        ],
      ),
    );
  }

  IconData _icon(CompareVerdict verdict) {
    return switch (verdict) {
      CompareVerdict.priceHigh => Icons.arrow_upward,
      CompareVerdict.priceLow => Icons.arrow_downward,
      CompareVerdict.specDiff => Icons.notes_outlined,
      CompareVerdict.qtyDiff => Icons.straighten_outlined,
      CompareVerdict.missingOurs => Icons.remove_circle_outline,
      CompareVerdict.extraTheirs => Icons.add_circle_outline,
      CompareVerdict.match => Icons.check_circle_outline,
    };
  }

  Color _color(CompareVerdict verdict) {
    return switch (verdict) {
      CompareVerdict.priceHigh => AppColors.down,
      CompareVerdict.priceLow => AppColors.up,
      CompareVerdict.extraTheirs || CompareVerdict.missingOurs => AppColors.primary,
      _ => AppColors.muted,
    };
  }

  Future<void> _exportPdf() async {
    setState(() => _exporting = true);
    try {
      final path = await ComparativeEstimatePdf().export(draft: widget.draft, comparative: comparative);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(path.contains('/') || path.contains('\\') ? 'Opened $path' : 'Exported $path')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }
}
