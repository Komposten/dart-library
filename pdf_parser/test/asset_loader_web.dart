import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// Loads a sample PDF from the gitignored `local/sample-files/` directory.
///
/// On the web the test runner serves the package root over HTTP, so the file
/// is fetched relative to the test page URL.
Future<Uint8List> loadAsset(String name) async {
  final uri = Uri.base.resolve('../local/sample-files/$name');
  final response = await http.get(uri);
  if (response.statusCode != 200) {
    throw StateError(
      'Sample file not found: $name (HTTP ${response.statusCode} from $uri)\n'
      'Please run `dart run test/setup.dart`.',
    );
  }
  return response.bodyBytes;
}
