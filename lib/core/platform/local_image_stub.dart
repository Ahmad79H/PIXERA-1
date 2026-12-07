import 'package:flutter/widgets.dart';

/// Web / non-IO fallback: no filesystem access, always render the fallback.
Widget localImage(String path, {required BoxFit fit, required Widget Function() fallback}) {
  return fallback();
}
