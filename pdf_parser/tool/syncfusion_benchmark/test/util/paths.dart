import 'dart:io';

/// Locates the root directory of the `pdf_parser` package.
///
/// The scripts live in `pdf_parser/tool/syncfusion_benchmark/`, so the package
/// root is normally found by walking up from the current directory. Running
/// from the repository root is also supported.
Directory findPdfParserRoot() {
  final cwd = Directory.current.absolute;

  var candidate = cwd;
  while (true) {
    if (_isPdfParserRoot(candidate)) {
      return candidate;
    }
    final parent = candidate.parent;
    if (parent.path == candidate.path) break;
    candidate = parent;
  }

  final nested = Directory('${cwd.path}/pdf_parser');
  if (_isPdfParserRoot(nested)) {
    return nested;
  }

  throw StateError(
    'Could not locate the pdf_parser package root. Run this script from '
    'pdf_parser/tool/syncfusion_benchmark/ or from the repository root.',
  );
}

bool _isPdfParserRoot(Directory dir) {
  final pubspec = File('${dir.path}/pubspec.yaml');
  if (!pubspec.existsSync()) return false;
  final content = pubspec.readAsStringSync();
  return RegExp(r'^name:\s*pdf_parser\s*$', multiLine: true).hasMatch(content);
}

/// Resolves a path relative to the `pdf_parser` package root.
File resolvePdfParserFile(String relativePath) =>
    File('${findPdfParserRoot().path}/$relativePath');
