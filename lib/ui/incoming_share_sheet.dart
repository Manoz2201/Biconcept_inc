import 'package:flutter/material.dart';

import '../data/incoming_share.dart';
import '../models/estimate_document.dart';
import '../models/estimate_models.dart';
import '../theme/app_theme.dart';
import '../util/format.dart';
import 'competitor_compare_page.dart';
import 'estimate_pdf_recover.dart';

Future<void> handleIncomingShare({
  required BuildContext context,
  required List<IncomingShareFile> files,
  required EstimateCatalog catalog,
  required List<EstimateDraft> drafts,
  required Future<void> Function() onChanged,
}) async {
  if (files.isEmpty || !context.mounted) return;
  final usable = [for (final file in files) if (file.canCompare || file.canRecover) file];
  if (usable.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Share a PDF, Word, or Excel file to compare a quote or recover an estimate.'),
      ),
    );
    return;
  }

  final choice = await showModalBottomSheet<_ShareAction>(
    context: context,
    showDragHandle: true,
    builder: (context) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Use in BiConcept', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 6),
              Text(
                usable.length == 1 ? usable.first.name : '${usable.length} files from another app',
                style: TextStyle(color: AppColors.muted, height: 1.35),
              ),
              const SizedBox(height: 16),
              if (usable.any((file) => file.canCompare))
                ListTile(
                  leading: const Icon(Icons.compare_arrows),
                  title: const Text('Compare with an estimate'),
                  subtitle: const Text('Match this competitor quote to a current or revised estimate'),
                  onTap: () => Navigator.pop(context, _ShareAction.compare),
                ),
              if (usable.any((file) => file.canRecover))
                ListTile(
                  leading: const Icon(Icons.picture_as_pdf_outlined),
                  title: const Text('Recover estimate from PDF'),
                  subtitle: const Text('Restore the client and quotation if this is a BiConcept PDF'),
                  onTap: () => Navigator.pop(context, _ShareAction.recover),
                ),
            ],
          ),
        ),
      );
    },
  );
  if (choice == null || !context.mounted) return;

  switch (choice) {
    case _ShareAction.compare:
      final file = usable.firstWhere((item) => item.canCompare, orElse: () => usable.first);
      final draft = await pickEstimateForShare(context, drafts: drafts);
      if (draft == null || !context.mounted) return;
      final bytes = await file.readBytes();
      if (!context.mounted) return;
      if (bytes == null || bytes.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not read the shared file.')),
        );
        return;
      }
      await compareWithCompetitorQuote(
        context,
        draft: draft,
        catalog: catalog,
        bytes: bytes,
        fileName: file.name,
      );
    case _ShareAction.recover:
      await recoverEstimatesFromPdf(
        context,
        catalog: catalog,
        onDone: onChanged,
        files: [for (final file in usable.where((item) => item.canRecover)) file],
      );
  }
}

Future<EstimateDraft?> pickEstimateForShare(
  BuildContext context, {
  required List<EstimateDraft> drafts,
}) async {
  if (drafts.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Create or recover an estimate first, then share the competitor quote again.')),
    );
    return null;
  }
  final items = [...drafts]
    ..sort((a, b) {
      final byClient = a.client.toLowerCase().compareTo(b.client.toLowerCase());
      if (byClient != 0) return byClient;
      final byProject = a.project.toLowerCase().compareTo(b.project.toLowerCase());
      if (byProject != 0) return byProject;
      return b.revision.compareTo(a.revision);
    });
  return showModalBottomSheet<EstimateDraft>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) {
      return SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.72,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Text(
                  'Which estimate should this quote compare against?',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final draft = items[index];
                    final subtitle = [
                      estimateDisplayCode(draft),
                      if (draft.superseded) 'Earlier revision',
                      inr(draft.totals.grandTotal),
                    ].join(' · ');
                    return ListTile(
                      title: Text(
                        draft.client.trim().isEmpty ? 'Untitled client' : draft.client,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '${draft.project.trim().isEmpty ? 'No project' : draft.project}\n$subtitle',
                      ),
                      isThreeLine: true,
                      onTap: () => Navigator.pop(context, draft),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

enum _ShareAction { compare, recover }
