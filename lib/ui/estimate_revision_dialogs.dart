import 'package:flutter/material.dart';

import '../data/draft_store.dart';
import '../data/estimate_revisions.dart';
import '../models/estimate_document.dart';
import '../models/estimate_models.dart';
import '../theme/app_theme.dart';
import '../util/format.dart';
import 'quotation_editor.dart';

Future<String?> promptEstimateRevisionNote(BuildContext context) async {
  final note = TextEditingController();
  final saved = await showDialog<bool>(
    context: context,
    builder: (context) {
      return AlertDialog(
        title: const Text('Revise quote'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'The current quotation stays on file. A new revision is created for negotiation.',
                style: TextStyle(color: AppColors.muted, height: 1.35),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: note,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: 'Why is this being revised? (optional)',
                  hintText: 'Client asked to reduce furniture / change scope',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Create revision')),
        ],
      );
    },
  );
  final text = note.text.trim();
  note.dispose();
  if (saved != true) return null;
  return text;
}

Future<EstimateDraft?> createEstimateRevision(
  BuildContext context,
  EstimateDraft source, {
  List<EstimateDraft>? existing,
}) async {
  final note = await promptEstimateRevisionNote(context);
  if (note == null || !context.mounted) return null;
  return reviseEstimate(source, note: note, existing: existing);
}

Future<void> showEstimateRevisionHistory(
  BuildContext context, {
  required EstimateDraft draft,
  required EstimateCatalog catalog,
  required List<EstimateDraft> drafts,
  required Future<void> Function() onChanged,
}) async {
  final history = estimateRevisionHistory(drafts, draft);
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (context) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Revision history', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(
                draft.client.isEmpty ? 'Quote record' : draft.client,
                style: TextStyle(color: AppColors.muted),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final item in history)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: CircleAvatar(
                          backgroundColor: item.superseded ? AppColors.cardHover : AppColors.primaryDim,
                          child: Text(
                            item.revisionLabel,
                            style: TextStyle(
                              color: item.superseded ? AppColors.muted : AppColors.primary,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        title: Text(
                          [
                            inr(item.totals.grandTotal),
                            item.superseded ? 'Record' : 'Current',
                          ].join(' · '),
                        ),
                        subtitle: Text(
                          [
                            '${item.date.day.toString().padLeft(2, '0')}/${item.date.month.toString().padLeft(2, '0')}/${item.date.year}',
                            if (item.revisionNote.trim().isNotEmpty) item.revisionNote.trim(),
                          ].join(' · '),
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () {
                          Navigator.pop(context);
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => QuotationEditorPage(catalog: catalog, draft: item),
                            ),
                          ).then((_) => onChanged());
                        },
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

Future<void> deleteEstimateRevision(
  EstimateDraft draft, {
  List<EstimateDraft>? existing,
}) {
  return deleteEstimateKeepingHistory(draft, existing: existing ?? []);
}

Future<List<EstimateDraft>> loadEstimateDrafts() => DraftStore().list();
