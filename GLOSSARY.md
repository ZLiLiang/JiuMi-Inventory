# JiuMi-Inventory

An offline-first, minimalist inventory notebook for apparel e-commerce and small businesses tracking **Style** (`Item Code`) and **SKU** (`Color × Size`) quantities across isolated **Warehouses** via a lightweight append-only ledger of **Stock Movements** with serverless **LAN Sync** between Android and Windows.

## Language

### Product & Catalog

**Style (款式)**:
An apparel model scoped to a specific **Warehouse** and uniquely identified within that **Warehouse** by its **Item Code**, grouping all **SKU** variants of that model and carrying an optional style-level note (such as wholesale supplier name).
_Avoid_: Product, Goods, Model, 商品, 货品, 款型

**Item Code (货号)**:
The unique business identifier of a **Style** within a **Warehouse**, used as the primary grouping and lookup key across inventory views and exports.
_Avoid_: Style Number, Product ID, 款号, 编码

**SKU (规格 / SKU)**:
A concrete, stock-tracked variant under a **Style**, uniquely identified by the combination of **Style** (**Item Code** within a **Warehouse**), **Color**, and **Size**.
_Avoid_: Variant, Item, Spec, 单品, 条目

**Color (颜色)**:
The color dimension of a **SKU** within a **Style**, entered freely with lightweight history suggestions.
_Avoid_: Shade, Hue, 色号

**Size (码数)**:
The size dimension (such as S/M/L/XL or 均码) of a **SKU** within a **Style**, entered freely with lightweight history suggestions and sorted in natural apparel order.
_Avoid_: Dimension, Spec, 尺码, 规格

### Warehouse & Inventory

**Warehouse (仓库)**:
An isolated inventory ledger (for example, representing a distinct partnership model or storage location), identified independently of its customizable display name. Each **Warehouse** maintains its own **Styles**, **SKUs**, and zero-stock entries without cross-warehouse spillover.
_Avoid_: Store, Location, Depot, 门店, 库房

**Default Warehouse (默认仓库)**:
The **Warehouse** selected automatically when the app opens; switchable among existing **Warehouses**.
_Avoid_: Primary Warehouse, Main Store, 主仓

**On-Hand Quantity (在库数量)**:
The current net quantity of a **SKU**, derived as the sum of all **Stock Movements** (`delta`) for that **SKU**. Inline edits floor at `0`, and zero-quantity **SKUs** remain visible under their **Style** for easy restocking until manually removed.
_Avoid_: Balance, Stock Level, Count, 库存数, 结存

### Stock Movements & Sync

**Stock Movement (库存变动记录)**:
An internal, append-only, atomic record storing a non-zero integer `delta` for a **SKU** (with UUID v7 ID, `device_id`, and UTC timestamp). Historical **Stock Movements** are never edited or deleted, enabling conflict-free bidirectional **LAN Sync** while keeping the UI completely simple (inline `+`/`−` and direct number input with auto-save).
_Avoid_: Log, Record, Transaction, 变动记录, 日志

**LAN Sync (局域网同步)**:
Serverless, peer-to-peer bidirectional synchronization between Android and Windows over the same local Wi-Fi network using a temporary local HTTP server, QR / 6-digit pairing code, and remembered last-peer one-tap reconnect—merging **Stock Movements** idempotently by UUID v7 and master data by last-write-wins without any cloud server or public internet traffic.
_Avoid_: Cloud Sync, Server Sync, 云同步

### Lifecycle

**Soft Delete (删除 / 软删)**:
Manually removing an obsolete **SKU** or **Style** from active views by stamping `deleted_at` (tombstone) so removals propagate cleanly across devices during **LAN Sync**, while preserving historical **Stock Movements** and allowing re-registration of the same key to restore the entry.
_Avoid_: Archive, Hard Delete, 归档, 停用, 下架
