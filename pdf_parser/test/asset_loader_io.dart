import 'dart:io';
import 'dart:typed_data';

import 'sample_files_info.dart';

/// Loads a sample PDF from the gitignored `local/sample-files/` directory.
Future<Uint8List> loadAsset(String name) async {
  final path = '$sampleFilesDir/$name';
  final file = File(path);
  if (!await file.exists()) {
    throw StateError(
      'Sample file not found: $path\n'
      'Please run `dart run test/setup.dart`.',
    );
  }
  return file.readAsBytes();
}
