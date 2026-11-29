import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/client_store.dart';
import '../../../models/client_record.dart';
import '../data/realty_interest_store.dart';
import '../data/realty_store.dart';
import '../domain/realty_models.dart';

final realtyStoreProvider = Provider<RealtyStore>((ref) => RealtyStore());

final realtyInterestStoreProvider = Provider<RealtyInterestStore>((ref) => RealtyInterestStore());

final realtyProjectsProvider = FutureProvider<List<RealtyProject>>((ref) {
  return ref.watch(realtyStoreProvider).list();
});

final realtyProjectProvider = FutureProvider.family<RealtyProject?, String>((ref, id) {
  return ref.watch(realtyStoreProvider).getById(id);
});

final realtyInterestsProvider = FutureProvider<List<RealtyBuyerInterest>>((ref) {
  return ref.watch(realtyInterestStoreProvider).list();
});

final realtyProjectInterestsProvider = FutureProvider.family<List<RealtyBuyerInterest>, String>((ref, projectId) {
  return ref.watch(realtyInterestStoreProvider).forProject(projectId);
});

final realtyClientsProvider = FutureProvider<List<ClientRecord>>((ref) {
  return ClientStore().list();
});

void invalidateRealtyInterest(WidgetRef ref, {String? projectId}) {
  ref.invalidate(realtyInterestsProvider);
  if (projectId != null) {
    ref.invalidate(realtyProjectInterestsProvider(projectId));
  } else {
    ref.invalidate(realtyProjectInterestsProvider);
  }
  ref.invalidate(realtyClientsProvider);
}
