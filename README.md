# queryflow-common

Shared QueryFlow domain types, error hierarchy, changelog/streaming enums, scalar values, and an off-GC open-addressed group hash table built on top of [`arrow-cr/arrow`](https://github.com/arrow-cr/arrow).

## Features

- **Error hierarchy:** `QueryFlow::Error`, `QueryFlow::CardinalityLimitError`, and Arrow error aliases (`MemoryLimitError`, `TypeError`, `SchemaError`, `CastError`, `ArithmeticError`, `IndexOutOfBoundsError`, `UnsupportedError`).
- **Streaming changelog & emission modes:** `QueryFlow::ChangelogOp` (`Insert` `+I`, `UpdateAfter` `+U`, `UpdateBefore` `-U`, `Delete` `-D`) with Z-set sign helpers, and `QueryFlow::EmitMode` (`Final`, `OnWatermark`, `Changes`).
- **Relational operators & identifiers:** `QueryFlow::BinaryOp` (arithmetic, comparison, logical), `QueryFlow::JoinType` (`Inner`, `Left`, `Right`, `Full`, `LeftSemi`, `LeftAnti`), and structured 1/2/3-part `QueryFlow::TableReference` (`table`, `schema.table`, `catalog.schema.table`).
- **Typed scalar literals (`QueryFlow::ScalarValue`):** Lossless/strict `cast_to` across numeric, decimal, temporal, string, binary, and interval types, plus `to_array` and O(1)-memory `to_constant_array` materialization.
- **Off-GC group hash table (`QueryFlow::FlatGroupTable`):** SwissTable-inspired 1-byte H2 control tags and arena-backed canonical byte keys with zero Boehm GC objects per key, `max_groups` cardinality enforcement, and zero-copy UTF-8 fast paths.

## Installation

Add this to your application's `shard.yml`:

```yaml
dependencies:
  queryflow-common:
    github: queryflow-cr/common
    branch: main
```

No external native libraries are required.

## Quick Example

```crystal
require "queryflow-common"

# Parse 1-, 2-, or 3-part table references
ref = QueryFlow::TableReference.parse("warehouse.analytics.events")
puts "#{ref.catalog} / #{ref.schema} / #{ref.table}"

# Typed scalar literals, casting, and Arrow materialization
pool = Arrow::MemoryPool.new
price = QueryFlow::ScalarValue.from(42_i64).cast_to(Arrow::DataType.float64)
arr = price.to_array(3, pool)
puts "Materialized #{arr.length} rows of #{arr.data_type}"
arr.release

# Changelog Z-set weights
op = QueryFlow::ChangelogOp::UpdateBefore
puts "#{op.tag} (sign=#{op.sign}, retract?=#{op.retract?})"

# Off-GC SwissTable-style group table
table = QueryFlow::FlatGroupTable.new(pool: pool, max_groups: 1_000_i64)
key = "east".to_slice
gid, inserted = table.find_or_insert(key.to_unsafe, key.size, 0x1234_5678_9abc_def0_u64)
puts "group_id=#{gid}, inserted=#{inserted}, total=#{table.group_count}"
table.release
```

## Testing

```bash
crystal spec
crystal spec -Dexecution_context
```

## License

MIT — see [LICENSE](LICENSE).
