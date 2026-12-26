enum UpdateErrorCode {
  networkError,
  httpError,
  invalidResponse,
  openBrowserFailed,
  downloadCancelled,
  checksumMissing,
  checksumMismatch,
  storageError,
  installFailed,
}

class UpdateException implements Exception {
  const UpdateException(
    this.code, {
    this.statusCode,
    this.detail,
  });

  final UpdateErrorCode code;
  final int? statusCode;
  final String? detail;

  @override
  String toString() {
    final parts = <String>[code.name];
    if (statusCode != null) {
      parts.add('status=$statusCode');
    }
    if (detail != null && detail!.isNotEmpty) {
      parts.add('detail=$detail');
    }
    return 'UpdateException(${parts.join(', ')})';
  }
}
