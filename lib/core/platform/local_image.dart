// Platform-selecting export: dart:io on mobile, stub on web.
//
// Platform-agnostic access to a locally stored image file (dart:io on mobile,
// graceful fallback on web so the UI never crashes).
export 'local_image_stub.dart' if (dart.library.io) 'local_image_io.dart';
