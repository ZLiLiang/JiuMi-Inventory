/// Typed error codes for inventory domain and catalog operations.
enum InventoryErrorCode {
  itemCodeRequired,
  colorRequired,
  sizeRequired,
  negativeQuantity,
  warehouseNameRequired,
  warehouseNotFound,
  defaultWarehouseNotFound,
  styleNotFound,
  skuNotFound,
  skuParentStyleNotFound,
  styleDeletedConflict,
  styleAlreadyExists,
  skuDeletedConflict,
  skuAlreadyExists,
  warehouseNameConflict,
}

/// Base exception for inventory domain and catalog operations.
class InventoryException implements Exception {
  const InventoryException(
    this.code, {
    this.itemCode,
    this.color,
    this.size,
    this.warehouseName,
  });

  final InventoryErrorCode code;
  final String? itemCode;
  final String? color;
  final String? size;
  final String? warehouseName;

  @override
  String toString() {
    final parts = <String>[code.name];
    if (itemCode != null) parts.add('itemCode=$itemCode');
    if (color != null) parts.add('color=$color');
    if (size != null) parts.add('size=$size');
    if (warehouseName != null) parts.add('warehouseName=$warehouseName');
    return '$runtimeType(${parts.join(', ')})';
  }
}

/// Thrown when user input fails validation (blank required field, negative qty).
class InventoryValidationException extends InventoryException {
  const InventoryValidationException(
    super.code, {
    super.itemCode,
    super.color,
    super.size,
    super.warehouseName,
  });
}

/// Thrown when a rename or create operation collides with an existing unique key.
class InventoryConflictException extends InventoryException {
  const InventoryConflictException(
    super.code, {
    super.itemCode,
    super.color,
    super.size,
    super.warehouseName,
  });
}

/// Thrown when a referenced Warehouse, Style, or SKU does not exist (or is
/// soft-deleted where an active entity is required).
class InventoryNotFoundException extends InventoryException {
  const InventoryNotFoundException(
    super.code, {
    super.itemCode,
    super.color,
    super.size,
    super.warehouseName,
  });
}
