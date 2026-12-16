import 'package:dartz/dartz.dart';
import '../../../../core/errors/failures.dart';

/// Use case for validating a QR code format and extracting the box ID.
///
/// This is a pure domain use case with no repository dependency.
/// It validates that a raw QR string conforms to the CrabSense format
/// and extracts the box identifier from it.
///
/// Accepts printed /visit/box/<code> links, legacy CRABSENSE:BOX:<code>
/// tags, and bare box codes or GUIDs. The API resolves farm membership.
/// Requirements: 3.2, 3.3
class ValidateQRCodeUseCase {
  const ValidateQRCodeUseCase();

  static final _code = RegExp(r'^[A-Za-z0-9_-]+$');
  static const _prefix = 'CRABSENSE:BOX:';

  /// Parse a sticker locally. A URL is never opened or used as an API host.
  static String? boxCode(String raw) {
    final value = raw.trim();
    if (value.toUpperCase().startsWith(_prefix)) {
      final code = value.substring(_prefix.length);
      return _code.hasMatch(code) ? code : null;
    }
    if (_code.hasMatch(value)) return value.length >= 2 ? value : null;
    final uri = Uri.tryParse(value);
    if (uri == null) return null;
    final web =
        (uri.scheme == 'http' || uri.scheme == 'https') && uri.host.isNotEmpty;
    if (!web &&
        !(uri.scheme.isEmpty && !uri.hasAuthority && value.startsWith('/'))) {
      return null;
    }
    final path = uri.pathSegments;
    if (path.length != 3 ||
        path[0].toLowerCase() != 'visit' ||
        path[1].toLowerCase() != 'box' ||
        !_code.hasMatch(path[2])) {
      return null;
    }
    return path[2];
  }

  /// Validates the QR code format and extracts the box ID.
  ///
  /// Parameters:
  /// - [rawValue]: The raw string decoded from the QR code scanner
  ///
  /// Returns:
  /// - Right(String): The extracted box ID from a valid QR code
  /// - Left(ValidationFailure.required): rawValue is empty
  /// - Left(ValidationFailure.invalidFormat): QR code format is not
  ///   a recognized CrabSense format
  ///
  /// Requirements: 3.2, 3.3
  Either<Failure, String> call({required String rawValue}) {
    final trimmed = rawValue.trim();
    if (trimmed.isEmpty) {
      return const Left(ValidationFailure.required('QR code'));
    }

    final code = boxCode(trimmed);
    if (code == null) {
      return const Left(ValidationFailure.invalidFormat('QR code'));
    }
    return Right(code);
  }
}
