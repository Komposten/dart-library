/// Base class for all exceptions thrown by the PDF parser.
class PdfException implements Exception {
  final String message;

  const PdfException(this.message);

  @override
  String toString() => 'PdfException: $message';
}

/// Thrown when a PDF file is malformed or cannot be parsed.
class PdfFormatException extends PdfException {
  /// Byte offset in the file where the problem was detected, if known.
  final int? offset;

  const PdfFormatException(super.message, [this.offset]);

  @override
  String toString() {
    final at = offset == null ? '' : ' (at byte $offset)';
    return 'PdfFormatException: $message$at';
  }
}

/// Thrown when a PDF is encrypted and cannot be read without decryption support.
class PdfEncryptedException extends PdfException {
  const PdfEncryptedException([
    super.message = 'Encrypted PDF files are not supported',
  ]);

  @override
  String toString() => 'PdfEncryptedException: $message';
}

/// Thrown when a PDF uses a feature that this parser does not support.
class PdfUnsupportedException extends PdfException {
  const PdfUnsupportedException(super.message);

  @override
  String toString() => 'PdfUnsupportedException: $message';
}
