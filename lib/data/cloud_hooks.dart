import '../features/realty/domain/realty_models.dart';
import '../models/client_record.dart';
import '../models/estimate_document.dart';

class CloudHooks {
  static Future<void> Function(ClientRecord client)? afterClientSave;
  static Future<void> Function(String id)? afterClientDelete;
  static Future<void> Function(EstimateDraft draft)? afterEstimateSave;
  static Future<void> Function(String id)? afterEstimateDelete;
  static Future<void> Function(Map<String, dynamic> overlay)? afterCatalogSave;
  static Future<void> Function(Map<String, dynamic> prefs)? afterPrefsSave;
  static Future<void> Function(Map<String, dynamic> prefs)? afterPrefsApplied;
  static Future<void> Function(RealtyProject project)? afterRealtySave;
  static Future<void> Function(String id)? afterRealtyDelete;
  static Future<void> Function(RealtyBuyerInterest interest)? afterRealtyInterestSave;
  static Future<void> Function(String id)? afterRealtyInterestDelete;
  static Future<void> Function(Map<String, dynamic> office)? afterOfficeSave;
}
