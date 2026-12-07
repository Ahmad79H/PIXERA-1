import 'dart:io';

import 'package:flutter/widgets.dart';

/// Mobile implementation: renders the cover image picked from the gallery.
Widget localImage(String path, {required BoxFit fit, required Widget Function() fallback}) {
  if (path.trim().isEmpty) return fallback();
  final file = File(path);
  if (!file.existsSync()) return fallback();
  return Image.file(
    file,
    fit: fit,
    errorBuilder: (context, error, stack) => fallback(),
  );
}
