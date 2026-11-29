import 'package:flutter/foundation.dart';
import 'package:printing/printing.dart';

const kMaxComparePdfPages = 20;
const kComparePdfDpiDesktop = 120.0;
const kComparePdfDpiWeb = 96.0;

class PdfPagePng {
  const PdfPagePng({
    required this.index,
    required this.bytes,
    required this.width,
    required this.height,
  });

  final int index;
  final Uint8List bytes;
  final int width;
  final int height;
}

/// Renders each PDF page to a PNG so quote text can be read from the image.
Future<List<PdfPagePng>> rasterPdfPages(
  Uint8List pdfBytes, {
  void Function(String message)? onProgress,
  int maxPages = kMaxComparePdfPages,
  double? dpi,
}) async {
  if (pdfBytes.isEmpty) {
    throw StateError('That PDF is empty.');
  }
  final info = await Printing.info();
  if (!info.canRaster) {
    throw StateError(
      'This device cannot turn PDF pages into images. Open the Windows app, or upload Excel / Word.',
    );
  }

  onProgress?.call('Rendering PDF pages as images…');
  final resolvedDpi = dpi ?? (kIsWeb ? kComparePdfDpiWeb : kComparePdfDpiDesktop);
  final pages = <PdfPagePng>[];
  var index = 0;
  await for (final page in Printing.raster(pdfBytes, dpi: resolvedDpi)) {
    if (pages.length >= maxPages) break;
    index += 1;
    onProgress?.call('Rendering page $index as an image…');
    pages.add(
      PdfPagePng(
        index: index,
        bytes: await page.toPng(),
        width: page.width,
        height: page.height,
      ),
    );
  }
  if (pages.isEmpty) {
    throw StateError('Could not render any pages from that PDF.');
  }
  return pages;
}
