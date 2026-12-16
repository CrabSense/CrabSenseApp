/// Compatibility keeps installed endpoints until TLS is provisioned.
/// Staging/production must specify an HTTPS API origin explicitly.
abstract final class ApiEnvironment {
  static const name =
      String.fromEnvironment('APP_ENV', defaultValue: 'compatibility');
  static const configured = String.fromEnvironment('API_BASE_URL');

  static String resolve(String fallback,
      {String environment = name, String base = configured}) {
    if (!const {'compatibility', 'development', 'staging', 'production'}
        .contains(environment)) {
      throw StateError('Invalid APP_ENV');
    }
    final strict = environment == 'staging' || environment == 'production';
    final origin =
        base.trim().isEmpty && !strict ? fallback.trim() : base.trim();
    final uri = Uri.tryParse(origin);
    if (uri == null ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path != '' && uri.path != '/') ||
        !(uri.scheme == 'https' || (!strict && uri.scheme == 'http'))) {
      throw StateError(
          'Set API_BASE_URL to an API origin without /api. Staging and production require HTTPS.');
    }
    return uri.origin;
  }
}
