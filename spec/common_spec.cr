require "./spec_helper"

describe "QueryFlow Common Domain Types" do
  it "aliases shared Arrow error classes and provides QueryFlow::Error & CardinalityLimitError" do
    QueryFlow::MemoryLimitError.should eq(Arrow::MemoryLimitError)
    QueryFlow::TypeError.should eq(Arrow::TypeError)
    QueryFlow::SchemaError.should eq(Arrow::SchemaError)
    QueryFlow::CastError.should eq(Arrow::CastError)
    QueryFlow::ArithmeticError.should eq(Arrow::ArithmeticError)
    QueryFlow::IndexOutOfBoundsError.should eq(Arrow::IndexOutOfBoundsError)
    QueryFlow::UnsupportedError.should eq(Arrow::UnsupportedError)

    err = QueryFlow::CardinalityLimitError.new(1001_i64, 1000_i64)
    err.should be_a(QueryFlow::Error)
    err.group_count.should eq(1001_i64)
    err.max_groups.should eq(1000_i64)
  end

  it "supports ChangelogOp, BinaryOp, JoinType, and TableReference" do
    QueryFlow::ChangelogOp::Insert.positive?.should be_true
    QueryFlow::ChangelogOp::Insert.tag.should eq("+I")
    QueryFlow::ChangelogOp::Delete.retract?.should be_true
    QueryFlow::ChangelogOp::Delete.sign.should eq(-1_i8)

    QueryFlow::BinaryOp::Add.arithmetic?.should be_true
    QueryFlow::BinaryOp::Eq.comparison?.should be_true
    QueryFlow::BinaryOp::And.logical?.should be_true
    QueryFlow::BinaryOp::Gte.symbol.should eq(">=")

    t1 = QueryFlow::TableReference.parse("orders")
    t1.to_s.should eq("orders")
    t2 = QueryFlow::TableReference.parse("public.orders")
    t2.schema.should eq("public")
    t2.table.should eq("orders")
    t3 = QueryFlow::TableReference.parse("prod.public.orders")
    t3.catalog.should eq("prod")
    t3.to_s.should eq("prod.public.orders")
  end
end

describe QueryFlow::ScalarValue do
  it "supports Bytes, Int128, IntervalMonthDayNano and null to_array for ALL TypeKinds" do
    with_checked_pool do |pool|
      sv_bin = QueryFlow::ScalarValue.from(Bytes[1, 2, 3])
      a_bin = sv_bin.to_array(3, pool).as(Arrow::BinaryViewArray)
      a_bin.to_a.should eq([Bytes[1, 2, 3], Bytes[1, 2, 3], Bytes[1, 2, 3]])
      a_bin.release

      sv_dec = QueryFlow::ScalarValue.decimal128(12345_i128, 10, 2)
      sv_dec.to_s.should eq("123.45")
      a_dec = sv_dec.to_array(2, pool).as(Arrow::Decimal128Array)
      a_dec.to_a.should eq([12345_i128, 12345_i128])
      a_dec.data_type.should eq(Arrow::DataType.decimal128(10, 2))
      a_dec.release

      iv = Arrow::IntervalMonthDayNano.new(1, 2, 3_i64)
      sv_iv = QueryFlow::ScalarValue.from(iv)
      a_iv = sv_iv.to_array(2, pool).as(Arrow::IntervalArray)
      a_iv.to_a.should eq([iv, iv])
      a_iv.release

      all_types = [
        Arrow::DataType.null,
        Arrow::DataType.boolean,
        Arrow::DataType.int8,
        Arrow::DataType.int16,
        Arrow::DataType.int32,
        Arrow::DataType.int64,
        Arrow::DataType.uint8,
        Arrow::DataType.uint16,
        Arrow::DataType.uint32,
        Arrow::DataType.uint64,
        Arrow::DataType.float32,
        Arrow::DataType.float64,
        Arrow::DataType.utf8_view,
        Arrow::DataType.binary_view,
        Arrow::DataType.date32,
        Arrow::DataType.timestamp(Arrow::TimeUnit::Millisecond, "UTC"),
        Arrow::DataType.duration(Arrow::TimeUnit::Microsecond),
        Arrow::DataType.decimal128(18, 4),
        Arrow::DataType.interval(Arrow::IntervalUnit::YearMonth),
        Arrow::DataType.interval(Arrow::IntervalUnit::DayTime),
        Arrow::DataType.interval(Arrow::IntervalUnit::MonthDayNano),
        Arrow::DataType.list(Arrow::DataType.int64),
        Arrow::DataType.struct_type([{"a", Arrow::DataType.int32}, {"b", Arrow::DataType.utf8_view}]),
        Arrow::DataType.map(Arrow::DataType.utf8_view, Arrow::DataType.decimal128(10, 2)),
        Arrow::DataType.dictionary(Arrow::DataType.int32, Arrow::DataType.utf8_view),
        Arrow::DataType.list(Arrow::DataType.struct_type([{"m", Arrow::DataType.map(Arrow::DataType.utf8_view, Arrow::DataType.binary_view)}])),
      ]

      all_types.each do |dt|
        arr = QueryFlow::ScalarValue.null(dt).to_array(4, pool)
        arr.data_type.should eq(dt)
        arr.length.should eq(4)
        arr.null_count.should eq(4)
        arr.release

        empty_arr = QueryFlow::ScalarValue.null(dt).to_array(0, pool)
        empty_arr.length.should eq(0)
        empty_arr.release
      end
    end
  end

  it "rescales Timestamp units and converts Date32 <-> Timestamp in cast_to" do
    ts_s = QueryFlow::ScalarValue.timestamp(1_700_000_000_i64, Arrow::TimeUnit::Second)
    ts_ms = ts_s.cast_to(Arrow::DataType.timestamp(Arrow::TimeUnit::Millisecond))
    ts_ms.value.should eq(1_700_000_000_000_i64)

    ts_us = ts_ms.cast_to(Arrow::DataType.timestamp(Arrow::TimeUnit::Microsecond))
    ts_us.value.should eq(1_700_000_000_000_000_i64)

    ts_ns = ts_us.cast_to(Arrow::DataType.timestamp(Arrow::TimeUnit::Nanosecond, "UTC"))
    ts_ns.value.should eq(1_700_000_000_000_000_000_i64)

    back_s = ts_ns.cast_to(Arrow::DataType.timestamp(Arrow::TimeUnit::Second))
    back_s.value.should eq(1_700_000_000_i64)

    d = QueryFlow::ScalarValue.date32(10_i32)
    d_ts_s = d.cast_to(Arrow::DataType.timestamp(Arrow::TimeUnit::Second))
    d_ts_s.value.should eq(864_000_i64)
    d_ts_ms = d.cast_to(Arrow::DataType.timestamp(Arrow::TimeUnit::Millisecond))
    d_ts_ms.value.should eq(864_000_000_i64)

    back_d = d_ts_ms.cast_to(Arrow::DataType.date32)
    back_d.value.should eq(10_i32)

    neg_ts = QueryFlow::ScalarValue.timestamp(-1_i64, Arrow::TimeUnit::Millisecond)
    neg_ts.cast_to(Arrow::DataType.date32).value.should eq(-1_i32)
  end
end

describe QueryFlow::FlatGroupTable do
  it "enforces max_groups raising CardinalityLimitError cleanly without leaks" do
    with_checked_pool do |pool|
      expect_raises(ArgumentError) do
        QueryFlow::FlatGroupTable.new(16, pool: pool, max_groups: -1_i64)
      end

      zero_tbl = QueryFlow::FlatGroupTable.new(16, pool: pool, max_groups: 0_i64)
      k0 = "first".to_slice
      h0 = Arrow::RowEncoder.hash_bytes(k0.to_unsafe, k0.size)
      expect_raises(QueryFlow::CardinalityLimitError) do
        zero_tbl.find_or_insert(k0.to_unsafe, k0.size, h0)
      end
      zero_tbl.group_count.should eq(0)
      zero_tbl.release

      tbl = QueryFlow::FlatGroupTable.new(16, pool: pool, max_groups: 3_i64)
      tbl.max_groups.should eq(3_i64)

      c_str = Arrow::Utf8ViewArray.from_values(["k1", "k2", "k3", "k2", "k4"], pool: pool)
      enc = Arrow::RowEncoder.encode([c_str] of Arrow::ColumnArray, 5, pool)

      3.times do |r|
        p = enc.row_ptr(r)
        l = enc.row_len(r)
        h = Arrow::RowEncoder.hash_bytes(p, l)
        gid, inserted = tbl.find_or_insert(p, l, h)
        gid.should eq(r)
        inserted.should be_true
      end
      tbl.group_count.should eq(3)

      p3 = enc.row_ptr(3)
      l3 = enc.row_len(3)
      h3 = Arrow::RowEncoder.hash_bytes(p3, l3)
      gid3, ins3 = tbl.find_or_insert(p3, l3, h3)
      gid3.should eq(1)
      ins3.should be_false

      p4 = enc.row_ptr(4)
      l4 = enc.row_len(4)
      h4 = Arrow::RowEncoder.hash_bytes(p4, l4)
      err = expect_raises(QueryFlow::CardinalityLimitError) do
        tbl.find_or_insert(p4, l4, h4)
      end
      err.group_count.should eq(4_i64)
      err.max_groups.should eq(3_i64)
      tbl.group_count.should eq(3)

      decoded = tbl.decode_keys([Arrow::DataType.utf8_view], pool)
      decoded[0].as(Arrow::Utf8ViewArray).to_a.should eq(["k1", "k2", "k3"])

      decoded.each(&.release)
      enc.release
      c_str.release
      tbl.release
    end
  end

  it "supports zero-copy find_or_insert_utf8 matching encoded RowEncoder bytes" do
    with_checked_pool do |pool|
      samples = (0..40).map { |len| "a" * len } + ["GET /api/v1/users", "POST /api/v1/orders", "00000000000000000000000000017700"]
      col = Arrow::Utf8ViewArray.from_values(samples, pool: pool)
      enc = Arrow::RowEncoder.encode([col] of Arrow::ColumnArray, samples.size, pool)
      tbl = QueryFlow::FlatGroupTable.new(16, pool: pool)
      begin
        samples.each_with_index do |s, i|
          expected_h = Arrow::RowEncoder.hash_bytes(enc.row_ptr(i), enc.row_len(i))
          raw = s.to_slice
          actual_h = Arrow::RowEncoder.hash_utf8_key(raw.to_unsafe, raw.size)
          actual_h.should eq(expected_h)

          gid, inserted = tbl.find_or_insert_utf8(raw.to_unsafe, raw.size, actual_h)
          inserted.should be_true
          gid.should eq(i)

          gid2, ins2 = tbl.find_or_insert(enc.row_ptr(i), enc.row_len(i), expected_h)
          ins2.should be_false
          gid2.should eq(gid)
        end

        decoded = tbl.decode_keys([Arrow::DataType.utf8_view], pool)
        begin
          decoded[0].as(Arrow::Utf8ViewArray).to_a.should eq(samples)
        ensure
          decoded.each(&.release)
        end
      ensure
        tbl.release
        enc.release
        col.release
      end
    end
  end

  it "releases partial allocations on MemoryLimitError during init and rehash without leaks" do
    [64_i64, 128_i64, 256_i64, 512_i64, 768_i64, 1024_i64].each do |lim|
      with_checked_pool(limit_bytes: lim) do |pool|
        begin
          tbl = QueryFlow::FlatGroupTable.new(64, pool: pool)
          tbl.release
        rescue QueryFlow::MemoryLimitError
          pool.used_bytes.should eq(0_i64)
          pool.live_allocations.should eq(0_i64)
        end
      end
    end

    tight_pool = Arrow::MemoryPool.new(limit_bytes: 768_i64)
    begin
      tbl = QueryFlow::FlatGroupTable.new(16, pool: tight_pool)
      begin
        expect_raises(QueryFlow::MemoryLimitError) do
          20.times do |i|
            k = "k#{i}".to_slice
            h = Arrow::RowEncoder.hash_bytes(k.to_unsafe, k.size)
            tbl.find_or_insert(k.to_unsafe, k.size, h)
          end
        end
        tbl.group_count.should eq(11)
      ensure
        tbl.release
      end
      tight_pool.used_bytes.should eq(0_i64)
      tight_pool.live_allocations.should eq(0_i64)
    ensure
      tight_pool.trim_cache
    end
  end
end
