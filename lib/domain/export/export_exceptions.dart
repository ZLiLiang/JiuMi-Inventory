enum ExportErrorCode {
  noDataToExport,
  warehouseNotFound,
  workbookEncodeFailed,
  exportCacheDirUnavailable,
  openFileFailed,
  openFolderFailed,
  shareFailed,
}

class ExportException implements Exception {
  const ExportException(this.code, {this.detail});

  final ExportErrorCode code;
  final String? detail;

  @override
  String toString() {
    if (detail != null && detail!.isNotEmpty) {
      return 'ExportException(${code.name}: $detail)';
    }
    return 'ExportException(${code.name})';
  }
}
