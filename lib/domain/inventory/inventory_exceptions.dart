/// Base exception for inventory domain and catalog operations.
class InventoryException implements Exception {
  const InventoryException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Thrown when user input fails validation (blank required field, negative qty).
class InventoryValidationException extends InventoryException {
  const InventoryValidationException(super.message);
}

/// Thrown when a rename or create operation collides with an existing unique key.
class InventoryConflictException extends InventoryException {
  const InventoryConflictException(super.message);
}

/// Thrown when a referenced Warehouse, Style, or SKU does not exist (or is
/// soft-deleted where an active entity is required).
class InventoryNotFoundException extends InventoryException {
  const InventoryNotFoundException(super.message);
}
