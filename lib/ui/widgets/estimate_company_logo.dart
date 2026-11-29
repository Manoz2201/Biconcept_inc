import 'package:flutter/material.dart';

import '../../core/config/env.dart';
import '../../features/catalog/data/storage_repository.dart';
import '../../models/company_profile.dart';

class EstimateCompanyLogo extends StatelessWidget {
  const EstimateCompanyLogo({
    super.key,
    this.fileId,
    required this.height,
    required this.width,
  });

  final String? fileId;
  final double height;
  final double width;

  static String? previewUrl(String? fileId, {int width = 560, int height = 200}) {
    final id = fileId?.trim() ?? '';
    if (id.isEmpty) return null;
    return StorageRepositoryImpl().getFilePreviewUrl(
      Env.portfolioImagesBucket,
      id,
      width: width,
      height: height,
    );
  }

  static String? viewUrl(String? fileId) {
    final id = fileId?.trim() ?? '';
    if (id.isEmpty) return null;
    return StorageRepositoryImpl().getFileViewUrl(Env.portfolioImagesBucket, id);
  }

  @override
  Widget build(BuildContext context) {
    final url = previewUrl(fileId, width: (width * 2).round(), height: (height * 2).round());
    final image = url == null
        ? Image.asset(
            estimateCompanyLogoAsset,
            height: height,
            width: width,
            fit: BoxFit.contain,
            alignment: Alignment.centerLeft,
            filterQuality: FilterQuality.high,
          )
        : Image.network(
            url,
            height: height,
            width: width,
            fit: BoxFit.contain,
            alignment: Alignment.centerLeft,
            filterQuality: FilterQuality.high,
            errorBuilder: (_, _, _) => Image.asset(
              estimateCompanyLogoAsset,
              height: height,
              width: width,
              fit: BoxFit.contain,
              alignment: Alignment.centerLeft,
              filterQuality: FilterQuality.high,
            ),
          );
    return ColoredBox(color: Colors.white, child: image);
  }
}
