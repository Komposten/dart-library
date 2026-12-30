# dart-library

A collection of Dart utilities, snippets and scripts provided as reusable packages.

All code in this library is cross-platform and works on both the Dart VM and on web. Most of the code is fully self-contained, with no third-party dependencies (including no dependencies to other packages defined in this repo).

<sub>**AI disclaimer:** Some of these packages contain AI-generated or AI-assisted code. Most AI-generated code has been audited, tested and often rewritten by me (@Komposten). See the README.md files for the individual packages for more details.</sub>

## Packages

| Package | Description | Dependencies |
|---------|-------------|--------------|
| [todo_or_die](todo_or_die) | Write TODOs in code that ensure you actually do them, with deadlines or other conditions as triggers. | None |
| [aside](aside) | Convenient and simple cross-platform isolate runners, like Flutter's `compute`.<br>- `Aside.run` for a simple task with a single return value<br>- `Aside.stream` for tasks that stream values<br>- `Aside.biStream` for full two-way communication | None |
| [pdf_parser](pdf_parser) | A fast PDF parser for extracting text and images. | [`archive`](https://pub.dev/packages/archive), [`brotli`](https://pub.dev/packages/brotli) |

> Note: `pdf_parser/tool/syncfusion_benchmark/` is a Flutter-only comparison tool for benchmarking against `syncfusion_flutter_pdf`; it is not a published package and is excluded from the pure-Dart CI.

## Usage

Add a package to your `pubspec.yaml` by referencing the repository path. For example:

```yaml
dependencies:
  aside:
    git:
      url: https://github.com/komposten/dart-library.git
      path: aside
      ref: <commit hash>
```
