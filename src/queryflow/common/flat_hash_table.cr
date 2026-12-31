require "arrow"
require "../errors"

module QueryFlow
  # Off-GC open-addressed hash table mapping canonical encoded byte keys to
  # dense integer group IDs (`0...group_count`).
  #
  # SwissTable-inspired 1-byte H2 control tags reject >99% of probe collisions
  # before touching the key arena, and stored `UInt64` hashes avoid re-hashing
  # during table growth. Zero Boehm GC objects per key.
  #
  # ```
  # pool = Arrow::MemoryPool.new
  # table = QueryFlow::FlatGroupTable.new(pool: pool, max_groups: 10_000_i64)
  # key = "us-east".to_slice
  # gid, inserted = table.find_or_insert(key.to_unsafe, key.size, 0x9e37_79b9_7f4a_7c15_u64)
  # table.release
  # ```
  class FlatGroupTable
    # Default initial power-of-two bucket capacity allocated for a new table.
    INITIAL_BUCKETS = 64
    # Sentinel control byte indicating an unoccupied hash bucket slot.
    EMPTY_CTRL = 0_u8

    # Arrow memory pool backing the off-GC control, bucket, and key arena buffers.
    getter pool : Arrow::MemoryPool
    # Number of distinct groups currently stored in the table.
    getter group_count : Int32 = 0
    # Current power-of-two number of hash buckets allocated.
    getter bucket_count : Int32
    # Optional maximum number of distinct groups allowed before raising `CardinalityLimitError`.
    getter max_groups : Int64?

    @ctrl : Arrow::AlignedBuffer
    @buckets : Arrow::AlignedBuffer # Int32[bucket_count]
    @key_arena : Arrow::BufferBuilder
    @key_offsets : Arrow::BufferBuilder # UInt64[group_count]
    @key_lengths : Arrow::BufferBuilder # UInt32[group_count]
    @key_hashes : Arrow::BufferBuilder  # UInt64[group_count]
    @grow_at : Int32

    # Allocates a new `FlatGroupTable` backed by `pool` with an optional
    # `max_groups` cardinality limit (raises `CardinalityLimitError` when exceeded).
    def initialize(
      initial_buckets : Int32 = INITIAL_BUCKETS,
      @pool : Arrow::MemoryPool = Arrow::MemoryPool.default,
      @max_groups : Int64? = nil,
    )
      if (limit = @max_groups) && limit < 0
        raise ArgumentError.new("max_groups cannot be negative: #{limit}")
      end

      cap = next_power_of_two(Math.max(16, initial_buckets))
      @bucket_count = cap
      @grow_at = ((cap.to_i64 * 7) // 10).to_i32

      ctrl : Arrow::AlignedBuffer? = nil
      buckets : Arrow::AlignedBuffer? = nil
      key_arena : Arrow::BufferBuilder? = nil
      key_offsets : Arrow::BufferBuilder? = nil
      key_lengths : Arrow::BufferBuilder? = nil
      key_hashes : Arrow::BufferBuilder? = nil

      begin
        ctrl = Arrow::AlignedBuffer.allocate(cap, pool: @pool, zero: true)
        buckets = Arrow::AlignedBuffer.allocate(cap.to_i64 * sizeof(Int32), pool: @pool, zero: false)
        key_arena = Arrow::BufferBuilder.new(256, pool: @pool)
        key_offsets = Arrow::BufferBuilder.new(cap.to_i64 * sizeof(UInt64), pool: @pool)
        key_lengths = Arrow::BufferBuilder.new(cap.to_i64 * sizeof(UInt32), pool: @pool)
        key_hashes = Arrow::BufferBuilder.new(cap.to_i64 * sizeof(UInt64), pool: @pool)
      rescue ex
        ctrl.try(&.release)
        buckets.try(&.release)
        key_arena.try(&.release)
        key_offsets.try(&.release)
        key_lengths.try(&.release)
        key_hashes.try(&.release)
        raise ex
      end

      @ctrl = ctrl.not_nil!
      @buckets = buckets.not_nil!
      @key_arena = key_arena.not_nil!
      @key_offsets = key_offsets.not_nil!
      @key_lengths = key_lengths.not_nil!
      @key_hashes = key_hashes.not_nil!
    end

    # Opens a scoped `FlatGroupTable`, yields it to the block, and deterministically
    # releases its off-GC buffers back to `pool` when the block exits.
    def self.open(
      initial_buckets : Int32 = INITIAL_BUCKETS,
      pool : Arrow::MemoryPool = Arrow::MemoryPool.default,
      max_groups : Int64? = nil,
      & : FlatGroupTable -> U
    ) : U forall U
      table = new(initial_buckets: initial_buckets, pool: pool, max_groups: max_groups)
      begin
        yield table
      ensure
        table.release
      end
    end

    # Returns `true` if no groups have been inserted yet.
    def empty? : Bool
      @group_count == 0
    end

    # Looks up an existing key, returning its `group_id` or `nil` (probe-only).
    @[AlwaysInline]
    def find(key_ptr : Pointer(UInt8), key_len : Int32, hash : UInt64) : Int32?
      mask = (@bucket_count - 1).to_u64
      slot = (hash & mask).to_i32
      tag = h2_tag(hash)

      ctrl_ptr = @ctrl.data_ptr
      buck_ptr = @buckets.as_ptr(Int32)
      arena_ptr = @key_arena.data_ptr
      off_ptr = @key_offsets.data_ptr.as(Pointer(UInt64))
      len_ptr = @key_lengths.data_ptr.as(Pointer(UInt32))

      loop do
        c = ctrl_ptr[slot]
        return nil if c == EMPTY_CTRL
        if c == tag
          gid = buck_ptr[slot]
          if len_ptr[gid].to_i32 == key_len
            if bytes_equal?(arena_ptr + off_ptr[gid], key_ptr, key_len)
              return gid
            end
          end
        end
        slot = (slot + 1) & (@bucket_count - 1)
      end
    end

    # Looks up a key or inserts a new group, returning `{group_id, inserted?}`.
    @[AlwaysInline]
    def find_or_insert(key_ptr : Pointer(UInt8), key_len : Int32, hash : UInt64) : {Int32, Bool}
      mask = (@bucket_count - 1).to_u64
      slot = (hash & mask).to_i32
      tag = h2_tag(hash)

      ctrl_ptr = @ctrl.data_ptr
      buck_ptr = @buckets.as_ptr(Int32)
      arena_ptr = @key_arena.data_ptr
      off_ptr = @key_offsets.data_ptr.as(Pointer(UInt64))
      len_ptr = @key_lengths.data_ptr.as(Pointer(UInt32))

      loop do
        c = ctrl_ptr[slot]
        if c == EMPTY_CTRL
          return insert_new_group(key_ptr, key_len, hash, tag, slot)
        elsif c == tag
          gid = buck_ptr[slot]
          if len_ptr[gid].to_i32 == key_len
            if bytes_equal?(arena_ptr + off_ptr[gid], key_ptr, key_len)
              return {gid, false}
            end
          end
        end
        slot = (slot + 1) & (@bucket_count - 1)
      end
    end

    @[NoInline]
    private def insert_new_group(
      key_ptr : Pointer(UInt8),
      key_len : Int32,
      hash : UInt64,
      tag : UInt8,
      slot : Int32,
    ) : {Int32, Bool}
      if (limit = @max_groups) && (@group_count.to_i64 + 1) > limit
        raise CardinalityLimitError.new(@group_count.to_i64 + 1, limit)
      end

      if @group_count >= @grow_at
        rehash(@bucket_count * 2)
        mask = (@bucket_count - 1).to_u64
        slot = (hash & mask).to_i32
        ctrl_ptr = @ctrl.data_ptr
        while ctrl_ptr[slot] != EMPTY_CTRL
          slot = (slot + 1) & (@bucket_count - 1)
        end
      end

      gid = @group_count
      prev_arena_len = @key_arena.byte_length
      prev_offsets_len = @key_offsets.byte_length
      prev_lengths_len = @key_lengths.byte_length
      prev_hashes_len = @key_hashes.byte_length
      begin
        offset = prev_arena_len.to_u64
        @key_arena.append_bytes(key_ptr, key_len)
        @key_offsets.append_value(offset)
        @key_lengths.append_value(key_len.to_u32)
        @key_hashes.append_value(hash)
      rescue ex
        @key_arena.truncate(prev_arena_len)
        @key_offsets.truncate(prev_offsets_len)
        @key_lengths.truncate(prev_lengths_len)
        @key_hashes.truncate(prev_hashes_len)
        raise ex
      end
      @ctrl.data_ptr[slot] = tag
      @buckets.as_ptr(Int32)[slot] = gid
      @group_count += 1
      {gid, true}
    end

    # Zero-copy lookup/insert for single-column non-null UTF-8 keys.
    # Avoids copying `[1_u8, u32_len, bytes]` into a scratch buffer on every row:
    # hashes and compares `str_ptr[0, str_len]` directly against `@key_arena + off + 5`,
    # only encoding the 5-byte Arrow::RowEncoder header when inserting a brand-new group.
    def find_or_insert_utf8(str_ptr : Pointer(UInt8), str_len : Int32, hash : UInt64) : {Int32, Bool}
      mask = (@bucket_count - 1).to_u64
      slot = (hash & mask).to_i32
      tag = h2_tag(hash)
      expected_len = 5 + str_len

      ctrl_ptr = @ctrl.data_ptr
      buck_ptr = @buckets.as_ptr(Int32)
      arena_ptr = @key_arena.data_ptr
      off_ptr = @key_offsets.data_ptr.as(Pointer(UInt64))
      len_ptr = @key_lengths.data_ptr.as(Pointer(UInt32))

      loop do
        c = ctrl_ptr[slot]
        if c == EMPTY_CTRL
          return insert_new_utf8_group(str_ptr, str_len, hash, tag, slot)
        elsif c == tag
          gid = buck_ptr[slot]
          if len_ptr[gid].to_i32 == expected_len
            base = arena_ptr + off_ptr[gid]
            if base[0] == 1_u8 && (str_len == 0 || bytes_equal?(base + 5, str_ptr, str_len))
              return {gid, false}
            end
          end
        end
        slot = (slot + 1) & (@bucket_count - 1)
      end
    end

    @[NoInline]
    private def insert_new_utf8_group(
      str_ptr : Pointer(UInt8),
      str_len : Int32,
      hash : UInt64,
      tag : UInt8,
      slot : Int32,
    ) : {Int32, Bool}
      if (limit = @max_groups) && (@group_count.to_i64 + 1) > limit
        raise CardinalityLimitError.new(@group_count.to_i64 + 1, limit)
      end

      if @group_count >= @grow_at
        rehash(@bucket_count * 2)
        mask = (@bucket_count - 1).to_u64
        slot = (hash & mask).to_i32
        ctrl_ptr = @ctrl.data_ptr
        while ctrl_ptr[slot] != EMPTY_CTRL
          slot = (slot + 1) & (@bucket_count - 1)
        end
      end

      gid = @group_count
      key_len = 5 + str_len
      prev_arena_len = @key_arena.byte_length
      prev_offsets_len = @key_offsets.byte_length
      prev_lengths_len = @key_lengths.byte_length
      prev_hashes_len = @key_hashes.byte_length
      hdr = uninitialized StaticArray(UInt8, 5)
      hdr_ptr = hdr.to_unsafe
      hdr_ptr[0] = 1_u8
      (hdr_ptr + 1).as(Pointer(UInt32)).value = str_len.to_u32
      begin
        offset = prev_arena_len.to_u64
        @key_arena.append_bytes(hdr_ptr, 5)
        @key_arena.append_bytes(str_ptr, str_len) if str_len > 0
        @key_offsets.append_value(offset)
        @key_lengths.append_value(key_len.to_u32)
        @key_hashes.append_value(hash)
      rescue ex
        @key_arena.truncate(prev_arena_len)
        @key_offsets.truncate(prev_offsets_len)
        @key_lengths.truncate(prev_lengths_len)
        @key_hashes.truncate(prev_hashes_len)
        raise ex
      end
      @ctrl.data_ptr[slot] = tag
      @buckets.as_ptr(Int32)[slot] = gid
      @group_count += 1
      {gid, true}
    end

    @[AlwaysInline]
    private def bytes_equal?(a : Pointer(UInt8), b : Pointer(UInt8), len : Int32) : Bool
      if len >= 8
        i = 0
        limit = len - 8
        va64 = 0_u64
        vb64 = 0_u64
        while i < limit
          Intrinsics.memcpy(pointerof(va64).as(Void*), (a + i).as(Void*), 8_u64, false)
          Intrinsics.memcpy(pointerof(vb64).as(Void*), (b + i).as(Void*), 8_u64, false)
          return false if va64 != vb64
          i += 8
        end
        Intrinsics.memcpy(pointerof(va64).as(Void*), (a + limit).as(Void*), 8_u64, false)
        Intrinsics.memcpy(pointerof(vb64).as(Void*), (b + limit).as(Void*), 8_u64, false)
        return va64 == vb64
      elsif len >= 4
        va32 = 0_u32
        vb32 = 0_u32
        Intrinsics.memcpy(pointerof(va32).as(Void*), a.as(Void*), 4_u64, false)
        Intrinsics.memcpy(pointerof(vb32).as(Void*), b.as(Void*), 4_u64, false)
        return false if va32 != vb32
        Intrinsics.memcpy(pointerof(va32).as(Void*), (a + (len - 4)).as(Void*), 4_u64, false)
        Intrinsics.memcpy(pointerof(vb32).as(Void*), (b + (len - 4)).as(Void*), 4_u64, false)
        return va32 == vb32
      else
        len.times do |k|
          return false if a[k] != b[k]
        end
        true
      end
    end

    # Decodes all `0...group_count` unique keys into typed `Arrow::ColumnArray`s.
    def decode_keys(key_types : Array(Arrow::DataType), pool : Arrow::MemoryPool = @pool) : Array(Arrow::ColumnArray)
      starts = @key_offsets.byte_length
      # Decoding also needs the end of the last key.
      @key_offsets.append_value(@key_arena.byte_length.to_u64)
      Arrow::RowEncoder.decode(
        @key_arena.data_ptr,
        @key_offsets.data_ptr.as(Pointer(UInt64)),
        @group_count,
        key_types,
        pool
      )
    ensure
      starts.try { |length| @key_offsets.truncate(length) }
    end

    # Releases all off-GC buffers owned by this table back to `#pool`.
    def release : Nil
      @ctrl.release
      @buckets.release
      @key_arena.release
      @key_offsets.release
      @key_lengths.release
      @key_hashes.release
      @group_count = 0
    end

    @[AlwaysInline]
    private def h2_tag(hash : UInt64) : UInt8
      # Non-zero 7-bit fingerprint from top hash bits (`0x80..0xFF`)
      (0x80_u8 | ((hash >> 57).to_u8 & 0x7F_u8))
    end

    private def rehash(new_bucket_count : Int32) : Nil
      new_ctrl = Arrow::AlignedBuffer.allocate(new_bucket_count, pool: @pool, zero: true)
      new_buckets = begin
        Arrow::AlignedBuffer.allocate(new_bucket_count.to_i64 * sizeof(Int32), pool: @pool, zero: false)
      rescue ex
        new_ctrl.release
        raise ex
      end

      nc_ptr = new_ctrl.data_ptr
      nb_ptr = new_buckets.as_ptr(Int32)
      hashes_ptr = @key_hashes.data_ptr.as(Pointer(UInt64))
      mask = (new_bucket_count - 1).to_u64

      @group_count.times do |gid|
        h = hashes_ptr[gid]
        tag = h2_tag(h)
        slot = (h & mask).to_i32
        while nc_ptr[slot] != EMPTY_CTRL
          slot = (slot + 1) & (new_bucket_count - 1)
        end
        nc_ptr[slot] = tag
        nb_ptr[slot] = gid
      end

      @ctrl.release
      @buckets.release
      @ctrl = new_ctrl
      @buckets = new_buckets
      @bucket_count = new_bucket_count
      @grow_at = ((new_bucket_count.to_i64 * 7) // 10).to_i32
    end

    private def next_power_of_two(n : Int32) : Int32
      v = (n - 1).to_u32
      v |= v >> 1
      v |= v >> 2
      v |= v >> 4
      v |= v >> 8
      v |= v >> 16
      (v + 1).to_i32
    end
  end
end
