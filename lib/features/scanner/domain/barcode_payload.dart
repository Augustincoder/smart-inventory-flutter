/// Tells retail barcodes apart from the other QR payloads that are printed on
/// the same label (marketing text, links, JSON, plain sentences).
///
/// The camera is already restricted to 1D barcode formats, but some devices
/// ignore that hint or report a QR through a different symbology, and image
/// pickers can hand us anything. This classifier is the last gate before a
/// payload is used as a product barcode, so the app never answers
/// "tovar topilmadi" for a code that was never a barcode.
///
/// It is deliberately conservative: anything a Code 128 / EAN label can
/// legitimately contain passes, and only payloads that cannot be barcodes are
/// rejected.
class BarcodeCandidate {
  const BarcodeCandidate({required this.raw, required this.is1D});

  final String raw;
  final bool is1D;
}

class BarcodeFrameDecision {
  const BarcodeFrameDecision({this.acceptedCode, this.rejectionHint});

  final String? acceptedCode;
  final String? rejectionHint;
}

abstract final class BarcodePayload {
  /// Longest payload the backend accepts for `Product.barcode`.
  static const int maxLength = 64;

  static final RegExp _allowedCharacters = RegExp(
    r'^[A-Za-z0-9\-_.:/+%# ]+$',
  );
  static final RegExp _urlLike = RegExp(
    r'^(https?:|www\.|tel:|mailto:|data:|t\.me/|wa\.me/|instagram\.com|facebook\.com|[a-z0-9\-]+\.(uz|ru|com|net|org|io|me)/)',
    caseSensitive: false,
  );

  /// `true` when [raw] can be a printed product barcode.
  static bool isRetailBarcode(String raw) {
    final code = raw.trim();
    if (code.isEmpty || code.length > maxLength) return false;

    // Anything outside printable ASCII (Uzbek text, emoji, quotes, braces)
    // cannot be encoded in the 1D symbologies we scan.
    if (!_allowedCharacters.hasMatch(code)) return false;

    if (_urlLike.hasMatch(code) || code.contains('://')) return false;

    final whitespaceRuns = RegExp(r'\s+').allMatches(code).length;
    if (whitespaceRuns > 0) {
      // A bare space can appear inside a Code 128 payload; a sentence cannot.
      if (whitespaceRuns > 1 || code.length > 20) return false;
    }

    // EAN/UPC/ITF payloads are digits only and never longer than 20 here;
    // longer digit strings are phone numbers, order ids or QR content.
    if (RegExp(r'^\d+$').hasMatch(code) && code.length > 20) return false;

    return true;
  }

  /// Short reason shown under the camera when a payload is skipped.
  ///
  /// Returns `null` for acceptable barcodes so callers can use
  /// `if (BarcodePayload.rejectionHint(raw) case final hint?) ...`.
  static String? rejectionHint(String raw) {
    final code = raw.trim();
    if (code.isEmpty || isRetailBarcode(code)) return null;
    if (code.length > maxLength) return 'Juda uzun matn - shtrix-kod emas';
    return 'QR kod matni - shtrix-kod emas';
  }

  static final RegExp _controlChars = RegExp(r'[\x00-\x1F\x7F]');

  /// Validates a QR payload when the user explicitly turns on QR mode (`SCAN-04`).
  static bool isSafeQrPayload(String raw) {
    final code = raw.trim();
    if (code.isEmpty || code.length > maxLength) return false;
    if (_controlChars.hasMatch(code)) return false;
    if ((code.startsWith('{') && code.endsWith('}')) ||
        (code.startsWith('[') && code.endsWith(']'))) {
      return false;
    }
    final whitespaceRuns = RegExp(r'\s+').allMatches(code).length;
    if (whitespaceRuns > 1) return false;
    return true;
  }

  /// Prioritizes 1D retail barcodes when a label has both a barcode and a QR
  /// code in the same camera frame.
  static BarcodeFrameDecision selectFromCandidates(
    Iterable<BarcodeCandidate> candidates, {
    bool allowQr = false,
  }) {
    String? firstNonEmptyRaw;

    // Pass 1: 1D retail barcode always wins.
    for (final c in candidates) {
      final trimmed = c.raw.trim();
      if (trimmed.isEmpty) continue;
      firstNonEmptyRaw ??= trimmed;
      if (c.is1D && isRetailBarcode(trimmed)) {
        return BarcodeFrameDecision(acceptedCode: trimmed);
      }
    }

    if (firstNonEmptyRaw == null) {
      return const BarcodeFrameDecision();
    }

    // Pass 2: no valid 1D barcode found in this frame.
    if (allowQr) {
      if (isSafeQrPayload(firstNonEmptyRaw)) {
        return BarcodeFrameDecision(acceptedCode: firstNonEmptyRaw);
      }
      return const BarcodeFrameDecision(
        rejectionHint: 'QR kod juda uzun yoki yaroqsiz formatda',
      );
    }

    return BarcodeFrameDecision(
      rejectionHint:
          rejectionHint(firstNonEmptyRaw) ??
          'QR kod o\'tkazib yuborildi — shtrix-kodga tuting',
    );
  }
}
