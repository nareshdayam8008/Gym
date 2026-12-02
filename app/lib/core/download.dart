import 'dart:typed_data';

import 'download_io.dart' if (dart.library.js_interop) 'download_web.dart' as impl;

/// Saves a file: browser download on web, share sheet on Android/iOS.
Future<void> saveFile(Uint8List bytes, String filename, String mime) => impl.saveFile(bytes, filename, mime);
