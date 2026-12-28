import 'dart:io';

const _sampleFilesUrl = 'https://github.com/py-pdf/sample-files.git';
const _sampleFilesDir = 'local/sample-files';

/// Pinned so changes in the sample-files repository cannot break the tests.
const _sampleFilesCommit = 'ef81aaf7595f8662f063375a9cd5cb6671ffb295';

/// Clones the py-pdf/sample-files repository into the gitignored `local/`
/// directory if the sample PDFs used by the tests are missing.
///
/// This is run before the tests in CI (see `.github/workflows/build.yaml`).
Future<void> main() async {
  final packageRoot = _findPackageRoot();
  final target = Directory('${packageRoot.path}/$_sampleFilesDir');

  if (_hasSampleFiles(target)) {
    stdout.writeln('Sample files already available in ${target.path}.');
    return;
  }

  if (target.existsSync()) {
    target.deleteSync(recursive: true);
  }
  target.parent.createSync(recursive: true);

  stdout.writeln(
    'Cloning $_sampleFilesUrl at $_sampleFilesCommit into ${target.path}...',
  );
  if (!await _cloneAtCommit(target)) {
    exitCode = 1;
    return;
  }
  stdout.writeln('Sample files cloned successfully.');
}

Future<bool> _cloneAtCommit(Directory target) async {
  // Initialize an empty repository and fetch only the pinned commit.
  if (!await _runGit(['init', target.path])) {
    return false;
  }
  if (!await _runGit([
    '-C',
    target.path,
    'remote',
    'add',
    'origin',
    _sampleFilesUrl,
  ])) {
    return false;
  }
  final fetched = await _runGit([
    '-C',
    target.path,
    'fetch',
    '--depth',
    '1',
    'origin',
    _sampleFilesCommit,
  ]);
  if (fetched) {
    return _runGit(['-C', target.path, 'checkout', '--detach', 'FETCH_HEAD']);
  }

  // Some Git servers do not allow fetching a commit by SHA. Fall back to a
  // full clone and check out the pinned commit from its history.
  target.deleteSync(recursive: true);
  if (!await _runGit(['clone', _sampleFilesUrl, target.path])) {
    return false;
  }
  return _runGit([
    '-C',
    target.path,
    'checkout',
    '--detach',
    _sampleFilesCommit,
  ]);
}

Future<bool> _runGit(List<String> args) async {
  final result = await Process.run('git', args);
  if (result.exitCode == 0) {
    return true;
  }
  stderr.writeln('git ${args.join(' ')} failed (exit ${result.exitCode}).');
  final output = result.stdout.toString().trim();
  if (output.isNotEmpty) {
    stderr.writeln(output);
  }
  final error = result.stderr.toString().trim();
  if (error.isNotEmpty) {
    stderr.writeln(error);
  }
  return false;
}

bool _hasSampleFiles(Directory dir) =>
    File('${dir.path}/files.json').existsSync();

Directory _findPackageRoot() {
  // When run as `dart run test/setup.dart`, Platform.script points at this
  // file, so the package root is two directories up.
  final scriptDir = File.fromUri(Platform.script).parent;
  if (scriptDir.path.endsWith('${Platform.pathSeparator}test')) {
    final candidate = scriptDir.parent;
    if (File('${candidate.path}/pubspec.yaml').existsSync()) {
      return candidate;
    }
  }
  // Fall back to the current directory (the package root in CI).
  final cwd = Directory.current;
  if (File('${cwd.path}/pubspec.yaml').existsSync()) {
    return cwd;
  }
  // If invoked from the repository root, use the pdf_parser package.
  final nested = Directory('${cwd.path}/pdf_parser');
  if (File('${nested.path}/pubspec.yaml').existsSync()) {
    return nested;
  }
  return cwd;
}
