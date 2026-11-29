import '../models/estimate_document.dart';
import 'draft_store.dart';

Future<EstimateDraft> reviseEstimate(
  EstimateDraft source, {
  String note = '',
  DraftStore? store,
  List<EstimateDraft>? existing,
}) async {
  final drafts = store ?? DraftStore();
  final family = existing ?? await drafts.list();
  final history = estimateRevisionHistory(family, source);
  final nextRevision = history.fold<int>(0, (max, item) => item.revision > max ? item.revision : max) + 1;
  for (final item in history) {
    if (item.superseded) continue;
    item
      ..rootId = source.familyId
      ..superseded = true
      ..updatedAt = DateTime.now();
    await drafts.save(item);
  }
  source.rootId = source.familyId;
  final next = source.spawnRevision(nextRevision: nextRevision, note: note);
  await drafts.save(next);
  return next;
}

Future<void> deleteEstimateKeepingHistory(
  EstimateDraft draft, {
  DraftStore? store,
  List<EstimateDraft>? existing,
}) async {
  final drafts = store ?? DraftStore();
  final family = existing ?? await drafts.list();
  final history = estimateRevisionHistory(family, draft);
  await drafts.delete(draft.id);
  if (draft.superseded) return;
  for (final item in history) {
    if (item.id == draft.id) continue;
    item
      ..superseded = false
      ..updatedAt = DateTime.now();
    await drafts.save(item);
    return;
  }
}
