import 'package:flutter/material.dart';

import '../../data/appwrite_auto_sync.dart';
import '../../theme/app_theme.dart';

Future<void> pullAppwriteSync(
  BuildContext context, {
  Future<void> Function()? onSynced,
}) async {
  await AppwriteAutoSync.instance.ensureStarted();
  await AppwriteAutoSync.instance.syncNow(silent: true);
  await onSynced?.call();
  if (!context.mounted) return;
  final error = AppwriteAutoSync.instance.lastError;
  if (error != null && error.trim().isNotEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
  }
}

class AppPullToSync extends StatelessWidget {
  const AppPullToSync({
    super.key,
    required this.child,
    this.onSynced,
  });

  final Widget child;
  final Future<void> Function()? onSynced;

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      color: AppColors.primary,
      displacement: 48,
      onRefresh: () => pullAppwriteSync(context, onSynced: onSynced),
      child: child,
    );
  }
}
