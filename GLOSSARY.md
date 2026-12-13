# JiuMi-Inventory

An offline-first inventory domain for footwear and apparel businesses tracking multi-variant stock quantities across multiple **Warehouses** via an append-only ledger of **Stock Movements**.

## Language

### Product & Catalog

**Style (款式)**:
A footwear or apparel model uniquely identified by its **Item Code**, grouping all **SKU** variants of that model and carrying shared attributes such as an optional lightweight note.
_Avoid_: Product, Goods, Model, 商品, 货品, 款型

**Item Code (货号)**:
The unique business identifier of a **Style**, used as the primary lookup key across inventory views and reports.
_Avoid_: Style Number, Product ID, 款号, 编码

**SKU (规格 / SKU)**:
A concrete, stock-tracked variant under a **Style**, uniquely identified by the combination of **Style** (**Item Code**), **Color**, and **Size**.
_Avoid_: Variant, Item, Spec, 单品, 条目

**Color (颜色)**:
The color dimension of a **SKU** within a **Style**.
_Avoid_: Shade, Hue, 色号

**Size (码数)**:
The size dimension (such as apparel S/M/L or footwear 35–45) of a **SKU** within a **Style**.
_Avoid_: Dimension, Spec, 尺码, 规格

### Warehouse & Inventory

**Warehouse (仓库)**:
A physical or logical location where **SKU** quantities are held, identified independently of its customizable display name.
_Avoid_: Store, Location, Depot, 门店, 库房

**Default Warehouse (默认仓库)**:
The **Warehouse** pre-selected by default for quick inventory operations; switchable among existing **Warehouses**.
_Avoid_: Primary Warehouse, Main Store, 主仓

**On-Hand Quantity (在库数量)**:
The current net quantity of a **SKU** in a specific **Warehouse**, derived as the sum of all **Stock Movements** for that pair; negative values are permitted and flagged as warnings.
_Avoid_: Balance, Stock Level, Count, 库存数, 结存

**Low Stock (低库存)**:
A warning state for an active **SKU** whose positive **On-Hand Quantity** in the selected **Warehouse** scope (single **Warehouse** or all-warehouse total) is at or below the global low-stock threshold; zero, negative, and **Archive** entries are excluded.
_Avoid_: Shortage, Reorder Alert, 缺货, 警戒库存

**Size Break (断码)**:
A partial-stock state for a **Color** within a **Style** where, in the selected **Warehouse** scope, at least one active **SKU** has positive **On-Hand Quantity** and at least one active **SKU** has zero or negative **On-Hand Quantity**.
_Avoid_: Broken Size, Missing Size, Out of Stock, 缺码, 尾货

### Stock Movements

**Stock Movement (库存流水)**:
An append-only, atomic record of a quantity change for a **SKU** in a **Warehouse**, optionally carrying a lightweight note; historical **Stock Movements** are never edited or deleted.
_Avoid_: Log, Record, Transaction, 变动记录, 日志

**Inbound (入库)**:
A **Stock Movement** that increases **On-Hand Quantity** by a positive integer, including opening stock recorded when creating a **SKU**.
_Avoid_: Stock-In, Receiving, Opening Stock, 进货, 期初建账

**Outbound (出库)**:
A **Stock Movement** that decreases **On-Hand Quantity** by a positive integer.
_Avoid_: Stock-Out, Dispatch, Sale, 发货, 销售

**Transfer (仓间调拨)**:
An atomic pair of **Stock Movements** moving a positive integer quantity of a **SKU** from a source **Warehouse** (decrease) to a distinct destination **Warehouse** (increase).
_Avoid_: Move, Relocation, 移库, 调货

**Stocktake (盘点校准)**:
A **Stock Movement** produced by entering a physical count for a **SKU** in a **Warehouse** and recording the non-zero difference (`actual − book`); zero-difference counts do not create a **Stock Movement**.
_Avoid_: Audit, Adjustment, Count Check, 盘点, 盈亏调整

**Reversal (撤销 / 冲正)**:
An explicit **Stock Movement** (or atomic pair for a **Transfer**) that negates a prior unreversed **Stock Movement** with an equal and opposite delta, marking the original as reversed so it cannot be reversed again.
_Avoid_: Undo, Delete Movement, Void, 删除流水, 回滚

### Lifecycle

**Archive (归档)**:
Soft-hiding a **Style** or **SKU** that has **Stock Movement** history so it leaves active lists while remaining restorable and preserving full history; archiving a **Style** hides its **SKUs**, and archived entries are read-only until restored. Only zero-history entries may be hard-deleted.
_Avoid_: Soft Delete, Disable, Deactivate, 停用, 下架
