import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../agent/gemini_client.dart';
import '../core/storage/secure_storage.dart';
import 'appwrite_backend.dart';
import 'appwrite_sync.dart';
import 'github_sync.dart';
import 'local_cache.dart';

class LlmSettings {
  const LlmSettings({
    required this.baseUrl,
    required this.model,
    required this.apiKey,
  });

  final String baseUrl;
  final String model;
  final String apiKey;

  bool get isConfigured => apiKey.trim().isNotEmpty && baseUrl.trim().isNotEmpty;
}

class GeminiSettings {
  const GeminiSettings({this.apiKey = '', this.model = SettingsStore.defaultGeminiModel});

  final String apiKey;
  final String model;

  bool get isConfigured => apiKey.trim().isNotEmpty;

  GeminiSettings sanitized() => GeminiSettings(
        apiKey: apiKey.trim().replaceAll(RegExp(r'\s'), ''),
        model: canonicalizeGeminiModel(model),
      );
}

class CloudflareAiSettings {
  const CloudflareAiSettings({this.accountId = '', this.apiToken = ''});

  final String accountId;
  final String apiToken;

  bool get isConfigured => accountId.trim().isNotEmpty && apiToken.trim().isNotEmpty;

  CloudflareAiSettings sanitized() => CloudflareAiSettings(
        accountId: sanitizeCloudflareAccountId(accountId),
        apiToken: sanitizeCloudflareApiToken(apiToken),
      );
}

String sanitizeCloudflareAccountId(String raw) {
  return raw.trim().replaceAll(RegExp(r'[^a-fA-F0-9]'), '');
}

String sanitizeCloudflareApiToken(String raw) {
  var token = raw.trim();
  if (token.toLowerCase().startsWith('bearer ')) {
    token = token.substring(7).trim();
  }
  if ((token.startsWith('"') && token.endsWith('"')) || (token.startsWith("'") && token.endsWith("'"))) {
    token = token.substring(1, token.length - 1).trim();
  }
  return token.replaceAll(RegExp(r'\s'), '');
}

class SettingsStore {
  SettingsStore({FlutterSecureStorage? storage})
      : _storage = SafeSecureStorage(storage: storage);

  static const _baseUrlKey = 'llm_base_url';
  static const _modelKey = 'llm_model';
  static const _apiKeyKey = 'llm_api_key';
  static const _geminiKeyKey = 'gemini_api_key';
  static const _geminiModelKey = 'gemini_model';
  static const _cfAccountKey = 'cf_account_id';
  static const _cfTokenKey = 'cf_api_token';
  static const _githubRepoKey = 'github_repo';
  static const _githubBranchKey = 'github_branch';
  static const _githubTokenKey = 'github_token';
  static const _githubSyncedAtKey = 'github_synced_at';
  static const _appwriteKeyKey = 'appwrite_api_key';
  static const _appwriteSyncedAtKey = 'appwrite_synced_at';

  static const defaultBaseUrl = 'https://api.deepseek.com/v1';
  static const defaultModel = 'deepseek-chat';
  static const defaultGeminiModel = kGeminiDefaultModel;

  final SafeSecureStorage _storage;

  Future<LlmSettings> load() async {
    final baseUrl = await _storage.read(_baseUrlKey);
    final model = await _storage.read(_modelKey);
    final apiKey = await _storage.read(_apiKeyKey);
    return LlmSettings(
      baseUrl: (baseUrl == null || baseUrl.trim().isEmpty) ? defaultBaseUrl : baseUrl.trim(),
      model: (model == null || model.trim().isEmpty) ? defaultModel : model.trim(),
      apiKey: apiKey ?? '',
    );
  }

  Future<void> save(LlmSettings settings) async {
    await _storage.write(_baseUrlKey, settings.baseUrl.trim());
    await _storage.write(_modelKey, settings.model.trim());
    await _storage.write(_apiKeyKey, settings.apiKey.trim());
  }

  Future<GeminiSettings> loadGemini() async {
    final prefs = await LocalCache.instance.loadPrefs();
    if (prefs.geminiApiKey.trim().isNotEmpty) {
      final fromCloud = GeminiSettings(
        apiKey: prefs.geminiApiKey.trim(),
        model: prefs.geminiModel.trim(),
      ).sanitized();
      if (prefs.geminiModel.trim() != fromCloud.model) {
        await saveGemini(fromCloud);
      }
      return fromCloud;
    }
    final apiKey = (await _storage.read(_geminiKeyKey))?.trim() ?? '';
    final model = (await _storage.read(_geminiModelKey))?.trim() ?? '';
    final local = GeminiSettings(
      apiKey: apiKey,
      model: model.isEmpty ? defaultGeminiModel : model,
    );
    if (local.apiKey.trim().isNotEmpty) {
      await saveGemini(local);
    }
    return local.sanitized();
  }

  Future<void> saveGemini(GeminiSettings settings, {bool syncToCloud = true}) async {
    final clean = settings.sanitized();
    if (syncToCloud) {
      await LocalCache.instance.updatePrefs((prefs) {
        prefs.geminiApiKey = clean.apiKey;
        prefs.geminiModel = clean.model;
      });
    }
    await _storage.write(_geminiKeyKey, clean.apiKey);
    await _storage.write(_geminiModelKey, clean.model);
  }

  Future<CloudflareAiSettings> loadCloudflare() async {
    final prefs = await LocalCache.instance.loadPrefs();
    if (prefs.cfAccountId.trim().isNotEmpty || prefs.cfApiToken.trim().isNotEmpty) {
      return CloudflareAiSettings(
        accountId: prefs.cfAccountId.trim(),
        apiToken: prefs.cfApiToken.trim(),
      ).sanitized();
    }
    final accountId = (await _storage.read(_cfAccountKey))?.trim() ?? '';
    final token = (await _storage.read(_cfTokenKey))?.trim() ?? '';
    if (accountId.isNotEmpty || token.isNotEmpty) {
      final migrated = CloudflareAiSettings(accountId: accountId, apiToken: token);
      await saveCloudflare(migrated);
      return migrated;
    }
    return const CloudflareAiSettings();
  }

  Future<void> saveCloudflare(CloudflareAiSettings settings, {bool syncToCloud = true}) async {
    final clean = settings.sanitized();
    if (syncToCloud) {
      await LocalCache.instance.updatePrefs((prefs) {
        prefs.cfAccountId = clean.accountId;
        prefs.cfApiToken = clean.apiToken;
      });
    }
    await _storage.write(_cfAccountKey, clean.accountId);
    await _storage.write(_cfTokenKey, clean.apiToken);
  }

  Future<GitHubCloudSettings> loadGitHub() async {
    final prefs = await LocalCache.instance.loadPrefs();
    if (prefs.githubToken.trim().isNotEmpty) {
      return GitHubCloudSettings(
        repo: prefs.githubRepo.trim(),
        token: prefs.githubToken.trim(),
      );
    }
    final repo = await _storage.read(_githubRepoKey);
    final branch = await _storage.read(_githubBranchKey);
    final token = await _storage.read(_githubTokenKey);
    final synced = await _storage.read(_githubSyncedAtKey);
    final local = GitHubCloudSettings(
      repo: repo ?? '',
      branch: (branch == null || branch.trim().isEmpty) ? 'main' : branch.trim(),
      token: token ?? '',
      lastSyncedAt: DateTime.tryParse(synced ?? ''),
    );
    if (local.token.trim().isNotEmpty || local.repo.trim().isNotEmpty) {
      await saveGitHub(local);
    }
    return local;
  }

  Future<void> saveGitHub(GitHubCloudSettings settings, {bool syncToCloud = true}) async {
    if (syncToCloud) {
      await LocalCache.instance.updatePrefs((prefs) {
        prefs.githubRepo = settings.repo.trim();
        prefs.githubToken = settings.token.trim();
      });
    }
    await _storage.write(_githubRepoKey, settings.repo.trim());
    await _storage.write(_githubBranchKey, settings.branch.trim().isEmpty ? 'main' : settings.branch.trim());
    await _storage.write(_githubTokenKey, settings.token.trim());
    if (settings.lastSyncedAt == null) {
      await _storage.delete(_githubSyncedAtKey);
    } else {
      await _storage.write(_githubSyncedAtKey, settings.lastSyncedAt!.toIso8601String());
    }
  }

  Future<void> applyCentralCredentials(AppPrefsCache prefs) async {
    // Cloud keys already live in LocalCache. Mirroring them into
    // FlutterSecureStorage on Windows races a locked/corrupt DPAPI file and is
    // not required for Gemini, Cloudflare, or GitHub loads.
  }

  Future<AppwriteCloudSettings> loadAppwrite() async {
    final synced = await _storage.read(_appwriteSyncedAtKey);
    final compiled = sanitizeAppwriteApiKey(AppwriteBackend.compiledApiKey);
    final stored = sanitizeAppwriteApiKey((await _storage.read(_appwriteKeyKey)) ?? '');
    final prefs = await LocalCache.instance.loadPrefs();
    final fromCloud = sanitizeAppwriteApiKey(prefs.appwriteApiKey);
    final cli = sanitizeAppwriteApiKey(await _cliApiKeyFor(AppwriteBackend.endpoint));
    final apiKey = [
      compiled,
      stored,
      fromCloud,
      cli,
    ].firstWhere(looksLikeAppwriteApiKey, orElse: () => '');
    if (looksLikeAppwriteApiKey(apiKey) &&
        !kIsWeb &&
        Platform.environment['FLUTTER_TEST'] != 'true') {
      if (stored != apiKey) {
        await _storage.write(_appwriteKeyKey, apiKey);
      }
      if (fromCloud != apiKey) {
        await LocalCache.instance.updatePrefs((item) {
          item.appwriteApiKey = apiKey;
        });
      }
    }
    return AppwriteBackend.settings(
      apiKey: apiKey,
      lastSyncedAt: DateTime.tryParse(synced ?? ''),
    );
  }

  Future<bool> hasCliAppwriteKey() async {
    return looksLikeAppwriteApiKey(await _cliApiKeyFor(AppwriteBackend.endpoint));
  }

  Future<String> storedAppwriteApiKey() async {
    return sanitizeAppwriteApiKey((await _storage.read(_appwriteKeyKey)) ?? '');
  }

  Future<void> saveAppwrite(AppwriteCloudSettings settings, {bool syncToCloud = true}) async {
    final key = sanitizeAppwriteApiKey(settings.apiKey);
    if (looksLikeAppwriteApiKey(key)) {
      await _storage.write(_appwriteKeyKey, key);
      if (syncToCloud) {
        final prefs = await LocalCache.instance.loadPrefs();
        if (sanitizeAppwriteApiKey(prefs.appwriteApiKey) != key) {
          await LocalCache.instance.updatePrefs((item) {
            item.appwriteApiKey = key;
          });
        }
      }
    }
    if (settings.lastSyncedAt == null) {
      await _storage.delete(_appwriteSyncedAtKey);
    } else {
      await _storage.write(_appwriteSyncedAtKey, settings.lastSyncedAt!.toIso8601String());
    }
  }

  Future<String> _cliApiKeyFor(String endpoint) async {
    if (kIsWeb || Platform.environment['FLUTTER_TEST'] == 'true') return '';
    try {
      final home = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
      if (home == null || home.isEmpty) return '';
      final file = File('$home/.appwrite/prefs.json');
      if (!await file.exists()) return '';
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return '';
      final want = normalizeAppwriteEndpoint(endpoint);
      var fallback = '';
      for (final value in decoded.values) {
        if (value is! Map) continue;
        final item = Map<String, dynamic>.from(value);
        if (normalizeAppwriteEndpoint(item['endpoint']?.toString() ?? '') != want) continue;
        final key = sanitizeAppwriteApiKey(item['key']?.toString() ?? '');
        if (looksLikeAppwriteApiKey(key)) return key;
        if (fallback.isEmpty && key.isNotEmpty) fallback = key;
      }
      return fallback;
    } catch (_) {}
    return '';
  }
}
