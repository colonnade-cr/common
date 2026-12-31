require "arrow"

module QueryFlow
  # Typed literal value used in logical expressions, constant folding, and
  # scalar-broadcast physical expressions.
  #
  # ```
  # pool = Arrow::MemoryPool.new
  # sv = QueryFlow::ScalarValue.from(42_i64).cast_to(Arrow::DataType.float64)
  # arr = sv.to_array(4, pool)
  # arr.release
  # ```
  struct ScalarValue
    # Union of Crystal runtime representations stored inside a `ScalarValue`.
    alias RawValue = Nil | Bool | Int8 | Int16 | Int32 | Int64 | Int128 | UInt8 | UInt16 | UInt32 | UInt64 | Float32 | Float64 | String | Bytes | Arrow::IntervalMonthDayNano

    # Number of seconds in a standard 86,400-second UTC day.
    SECS_PER_DAY = 86_400_i64

    # Logical Arrow data type of this scalar.
    getter data_type : Arrow::DataType
    # Underlying typed value, or `nil` for SQL `NULL`.
    getter value : RawValue

    # Constructs a SQL `NULL` scalar typed as `data_type`.
    def self.null(data_type : Arrow::DataType = Arrow::DataType.null) : ScalarValue
      new(data_type, nil)
    end

    # Constructs a typed `ScalarValue` from a `Bool`.
    def self.from(v : Bool) : ScalarValue
      new(Arrow::DataType.boolean, v)
    end

    # Constructs a typed `ScalarValue` from an `Int8`.
    def self.from(v : Int8) : ScalarValue
      new(Arrow::DataType.int8, v)
    end

    # Constructs a typed `ScalarValue` from an `Int16`.
    def self.from(v : Int16) : ScalarValue
      new(Arrow::DataType.int16, v)
    end

    # Constructs a typed `ScalarValue` from an `Int32`.
    def self.from(v : Int32) : ScalarValue
      new(Arrow::DataType.int32, v)
    end

    # Constructs a typed `ScalarValue` from an `Int64`.
    def self.from(v : Int64) : ScalarValue
      new(Arrow::DataType.int64, v)
    end

    # Constructs a `Decimal128` `ScalarValue` from an unscaled `Int128`.
    def self.from(v : Int128) : ScalarValue
      new(Arrow::DataType.decimal128, v)
    end

    # Constructs a typed `ScalarValue` from a `UInt8`.
    def self.from(v : UInt8) : ScalarValue
      new(Arrow::DataType.uint8, v)
    end

    # Constructs a typed `ScalarValue` from a `UInt16`.
    def self.from(v : UInt16) : ScalarValue
      new(Arrow::DataType.uint16, v)
    end

    # Constructs a typed `ScalarValue` from a `UInt32`.
    def self.from(v : UInt32) : ScalarValue
      new(Arrow::DataType.uint32, v)
    end

    # Constructs a typed `ScalarValue` from a `UInt64`.
    def self.from(v : UInt64) : ScalarValue
      new(Arrow::DataType.uint64, v)
    end

    # Constructs a typed `ScalarValue` from a `Float32`.
    def self.from(v : Float32) : ScalarValue
      new(Arrow::DataType.float32, v)
    end

    # Constructs a typed `ScalarValue` from a `Float64`.
    def self.from(v : Float64) : ScalarValue
      new(Arrow::DataType.float64, v)
    end

    # Constructs a `Utf8View` `ScalarValue` from a `String`.
    def self.from(v : String) : ScalarValue
      new(Arrow::DataType.utf8_view, v)
    end

    # Constructs a `BinaryView` `ScalarValue` from a `Bytes` slice.
    def self.from(v : Bytes) : ScalarValue
      new(Arrow::DataType.binary_view, v)
    end

    # Constructs an `Interval(MonthDayNano)` `ScalarValue` from an `Arrow::IntervalMonthDayNano`.
    def self.from(v : Arrow::IntervalMonthDayNano) : ScalarValue
      new(Arrow::DataType.interval(Arrow::IntervalUnit::MonthDayNano), v)
    end

    # Constructs a SQL `NULL` `ScalarValue` from `nil`.
    def self.from(v : Nil) : ScalarValue
      null
    end

    # Returns `v` unchanged when already a `ScalarValue`.
    def self.from(v : ScalarValue) : ScalarValue
      v
    end

    # Constructs a `Date32` scalar from days since the Unix epoch (`1970-01-01`).
    def self.date32(days : Int32) : ScalarValue
      new(Arrow::DataType.date32, days)
    end

    # Constructs a `Timestamp` scalar with the given time `unit` and optional timezone `tz`.
    def self.timestamp(nanos : Int64, unit : Arrow::TimeUnit = Arrow::TimeUnit::Nanosecond, tz : String? = nil) : ScalarValue
      new(Arrow::DataType.timestamp(unit, tz), nanos)
    end

    # Constructs a `Duration` scalar in the specified `Arrow::TimeUnit`.
    def self.duration(value : Int64, unit : Arrow::TimeUnit = Arrow::TimeUnit::Nanosecond) : ScalarValue
      new(Arrow::DataType.duration(unit), value)
    end

    # Constructs a `Decimal128(precision, scale)` scalar from its unscaled `Int128` value.
    def self.decimal128(value : Int128, precision : Int = 38, scale : Int = 0) : ScalarValue
      new(Arrow::DataType.decimal128(precision, scale), value)
    end

    # Constructs an `Interval` scalar from an `Arrow::IntervalMonthDayNano`.
    def self.interval(
      value : Arrow::IntervalMonthDayNano,
      unit : Arrow::IntervalUnit = Arrow::IntervalUnit::MonthDayNano,
    ) : ScalarValue
      new(Arrow::DataType.interval(unit), value)
    end

    # Creates a `ScalarValue` directly from an explicit `data_type` and `value`.
    def initialize(@data_type : Arrow::DataType, @value : RawValue)
    end

    # Returns `true` if this scalar represents SQL `NULL`.
    def null? : Bool
      @value.nil?
    end

    # Attempts a lossless/strict cast of this scalar to `target_type`.
    def cast_to(target_type : Arrow::DataType, strict : Bool = true) : ScalarValue
      return ScalarValue.new(target_type, nil) if @value.nil?
      return self if @data_type == target_type

      v = @value

      # Timestamp <-> Timestamp unit rescaling
      if @data_type.kind.timestamp? && target_type.kind.timestamp?
        src_u = @data_type.time_unit || Arrow::TimeUnit::Nanosecond
        dst_u = target_type.time_unit || Arrow::TimeUnit::Nanosecond
        rescaled = rescale_time_unit(v.as(Int64), src_u, dst_u)
        if rescaled.nil?
          return ScalarValue.new(target_type, nil) unless strict
          raise CastError.new("Timestamp overflow casting #{v} from #{@data_type} to #{target_type}")
        end
        return ScalarValue.new(target_type, rescaled)
      end

      # Duration <-> Duration unit rescaling
      if @data_type.kind.duration? && target_type.kind.duration?
        src_u = @data_type.time_unit || Arrow::TimeUnit::Nanosecond
        dst_u = target_type.time_unit || Arrow::TimeUnit::Nanosecond
        rescaled = rescale_time_unit(v.as(Int64), src_u, dst_u)
        if rescaled.nil?
          return ScalarValue.new(target_type, nil) unless strict
          raise CastError.new("Duration overflow casting #{v} from #{@data_type} to #{target_type}")
        end
        return ScalarValue.new(target_type, rescaled)
      end

      # Date32 -> Timestamp(unit)
      if @data_type.kind.date32? && target_type.kind.timestamp?
        days = v.as(Int32).to_i64
        dst_u = target_type.time_unit || Arrow::TimeUnit::Nanosecond
        mult = SECS_PER_DAY * time_unit_ticks_per_second(dst_u)
        if days > Int64::MAX.tdiv(mult) || days < Int64::MIN.tdiv(mult)
          return ScalarValue.new(target_type, nil) unless strict
          raise CastError.new("Date32 overflow casting #{days} to #{target_type}")
        end
        return ScalarValue.new(target_type, days * mult)
      end

      # Timestamp(unit) -> Date32
      if @data_type.kind.timestamp? && target_type.kind.date32?
        src_u = @data_type.time_unit || Arrow::TimeUnit::Nanosecond
        ticks_per_day = SECS_PER_DAY * time_unit_ticks_per_second(src_u)
        # Floor division so negative timestamps map to the preceding calendar date.
        days = v.as(Int64) // ticks_per_day
        if days >= Int32::MIN && days <= Int32::MAX
          return ScalarValue.new(target_type, days.to_i32)
        elsif !strict
          return ScalarValue.new(target_type, nil)
        else
          raise CastError.new("Timestamp #{v} out of Date32 range")
        end
      end

      case target_type.kind
      when .float64?
        case v
        when Int8, Int16, Int32, Int64, UInt8, UInt16, UInt32, UInt64, Float32, Float64
          return ScalarValue.new(target_type, v.to_f64)
        when Int128
          sc = @data_type.decimal128? ? @data_type.decimal_scale.to_i32 : 0
          return ScalarValue.new(target_type, v.to_f64 / (10.0 ** sc))
        end
      when .float32?
        case v
        when Int8, Int16, Int32, Int64, UInt8, UInt16, UInt32, UInt64, Float32, Float64
          return ScalarValue.new(target_type, v.to_f32)
        when Int128
          sc = @data_type.decimal128? ? @data_type.decimal_scale.to_i32 : 0
          return ScalarValue.new(target_type, (v.to_f64 / (10.0 ** sc)).to_f32)
        end
      when .int64?, .timestamp?, .duration?
        case v
        when Int8, Int16, Int32, Int64, UInt8, UInt16, UInt32
          return ScalarValue.new(target_type, v.to_i64)
        when Int128
          sc = @data_type.decimal128? ? @data_type.decimal_scale.to_i32 : 0
          scaled = sc > 0 ? v.tdiv(Arrow::Decimal128Array::POW10_U128[sc].to_i128!) : (sc < 0 ? v * Arrow::Decimal128Array::POW10_U128[-sc].to_i128! : v)
          if scaled >= Int64::MIN && scaled <= Int64::MAX
            return ScalarValue.new(target_type, scaled.to_i64)
          elsif !strict
            return ScalarValue.new(target_type, nil)
          end
        when UInt64
          if v <= Int64::MAX.to_u64
            return ScalarValue.new(target_type, v.to_i64)
          elsif !strict
            return ScalarValue.new(target_type, nil)
          end
        when Float32, Float64
          if !v.nan? && !v.infinite? && v >= Int64::MIN.to_f64 && v <= Int64::MAX.to_f64
            return ScalarValue.new(target_type, v.to_i64)
          elsif !strict
            return ScalarValue.new(target_type, nil)
          end
        end
      when .int32?, .date32?
        case v
        when Int8, Int16, Int32, Int64, UInt8, UInt16, UInt32, UInt64
          if v >= Int32::MIN && v <= Int32::MAX
            return ScalarValue.new(target_type, v.to_i32)
          elsif !strict
            return ScalarValue.new(target_type, nil)
          end
        when Float32, Float64
          if !v.nan? && !v.infinite? && v >= Int32::MIN.to_f64 && v <= Int32::MAX.to_f64
            return ScalarValue.new(target_type, v.to_i32)
          elsif !strict
            return ScalarValue.new(target_type, nil)
          end
        end
      when .int16?
        case v
        when Int8, Int16, Int32, Int64, UInt8, UInt16, UInt32, UInt64
          if v >= Int16::MIN && v <= Int16::MAX
            return ScalarValue.new(target_type, v.to_i16)
          elsif !strict
            return ScalarValue.new(target_type, nil)
          end
        when Float32, Float64
          if !v.nan? && !v.infinite? && v >= Int16::MIN.to_f64 && v <= Int16::MAX.to_f64
            return ScalarValue.new(target_type, v.to_i16)
          elsif !strict
            return ScalarValue.new(target_type, nil)
          end
        end
      when .int8?
        case v
        when Int8, Int16, Int32, Int64, UInt8, UInt16, UInt32, UInt64
          if v >= Int8::MIN && v <= Int8::MAX
            return ScalarValue.new(target_type, v.to_i8)
          elsif !strict
            return ScalarValue.new(target_type, nil)
          end
        when Float32, Float64
          if !v.nan? && !v.infinite? && v >= Int8::MIN.to_f64 && v <= Int8::MAX.to_f64
            return ScalarValue.new(target_type, v.to_i8)
          elsif !strict
            return ScalarValue.new(target_type, nil)
          end
        end
      when .uint8?
        case v
        when Int8, Int16, Int32, Int64, UInt8, UInt16, UInt32, UInt64
          if v >= 0 && v <= UInt8::MAX
            return ScalarValue.new(target_type, v.to_u8)
          elsif !strict
            return ScalarValue.new(target_type, nil)
          end
        when Float32, Float64
          if !v.nan? && !v.infinite? && v >= 0.0 && v <= UInt8::MAX.to_f64
            return ScalarValue.new(target_type, v.to_u8)
          elsif !strict
            return ScalarValue.new(target_type, nil)
          end
        end
      when .uint16?
        case v
        when Int8, Int16, Int32, Int64, UInt8, UInt16, UInt32, UInt64
          if v >= 0 && v <= UInt16::MAX
            return ScalarValue.new(target_type, v.to_u16)
          elsif !strict
            return ScalarValue.new(target_type, nil)
          end
        when Float32, Float64
          if !v.nan? && !v.infinite? && v >= 0.0 && v <= UInt16::MAX.to_f64
            return ScalarValue.new(target_type, v.to_u16)
          elsif !strict
            return ScalarValue.new(target_type, nil)
          end
        end
      when .uint32?
        case v
        when Int8, Int16, Int32, Int64, UInt8, UInt16, UInt32, UInt64
          if v >= 0 && v <= UInt32::MAX
            return ScalarValue.new(target_type, v.to_u32)
          elsif !strict
            return ScalarValue.new(target_type, nil)
          end
        when Float32, Float64
          if !v.nan? && !v.infinite? && v >= 0.0 && v <= UInt32::MAX.to_f64
            return ScalarValue.new(target_type, v.to_u32)
          elsif !strict
            return ScalarValue.new(target_type, nil)
          end
        end
      when .uint64?
        case v
        when Int8, Int16, Int32, Int64
          if v >= 0
            return ScalarValue.new(target_type, v.to_u64)
          elsif !strict
            return ScalarValue.new(target_type, nil)
          end
        when UInt8, UInt16, UInt32, UInt64
          return ScalarValue.new(target_type, v.to_u64)
        when Float32, Float64
          if !v.nan? && !v.infinite? && v >= 0.0 && v <= UInt64::MAX.to_f64
            return ScalarValue.new(target_type, v.to_u64)
          elsif !strict
            return ScalarValue.new(target_type, nil)
          end
        end
      when .decimal128?
        dst_p = target_type.decimal_precision.to_i32
        dst_s = target_type.decimal_scale.to_i32
        max_mag = Arrow::Decimal128Array::POW10_U128[dst_p]
        case v
        when Int8, Int16, Int32, Int64, UInt8, UInt16, UInt32, UInt64
          raw = v.to_i128
          rescaled = rescale_decimal128(raw, 0, dst_s, max_mag)
          if rescaled
            return ScalarValue.new(target_type, rescaled)
          elsif !strict
            return ScalarValue.new(target_type, nil)
          end
        when Int128
          src_s = @data_type.decimal128? ? @data_type.decimal_scale.to_i32 : 0
          rescaled = rescale_decimal128(v, src_s, dst_s, max_mag)
          if rescaled
            return ScalarValue.new(target_type, rescaled)
          elsif !strict
            return ScalarValue.new(target_type, nil)
          end
        when String
          begin
            parsed = Arrow::Decimal128Array.parse(v, dst_p, dst_s)
            return ScalarValue.new(target_type, parsed)
          rescue ex : CastError | ArgumentError
            return ScalarValue.new(target_type, nil) unless strict
            raise CastError.new(ex.message)
          end
        end
      when .boolean?
        case v
        when Bool then return ScalarValue.new(target_type, v)
        when Int8, Int16, Int32, Int64, UInt8, UInt16, UInt32, UInt64
          return ScalarValue.new(target_type, v != 0)
        end
      when .utf8_view?
        case v
        when Int128
          if @data_type.decimal128?
            return ScalarValue.new(target_type, Arrow::Decimal128Array.format_i128(v, @data_type.decimal_scale))
          end
          return ScalarValue.new(target_type, v.to_s)
        when Bytes
          return ScalarValue.new(target_type, String.new(v))
        else
          return ScalarValue.new(target_type, v.to_s)
        end
      when .binary_view?
        case v
        when Bytes
          return ScalarValue.new(target_type, v)
        when String
          return ScalarValue.new(target_type, v.to_slice.dup)
        end
      end

      raise CastError.new("Cannot cast ScalarValue(#{@value.inspect} : #{@data_type}) to #{target_type}")
    end

    # Materializes a length-`length` dense columnar array filled with this scalar.
    # Supports every `Arrow::TypeKind`, including null arrays for nested types
    # (`List`, `Struct`, `Map`, `Dictionary`), `Decimal128`, `BinaryView`, `Null`,
    # and `Interval`.
    def to_array(length : Int32, pool : Arrow::MemoryPool = Arrow::MemoryPool.default) : Arrow::ColumnArray
      case @data_type.kind
      when .null?
        Arrow::NullColumnArray.new(length)
      when .boolean?
        if @value.nil?
          Arrow::BooleanArray.from_nullable(Array(Bool?).new(length, nil), pool: pool)
        else
          Arrow::BooleanArray.from_values(Array(Bool).new(length, @value.as(Bool)), pool: pool)
        end
      when .int8?
        fill_primitive(Int8, length, pool)
      when .int16?
        fill_primitive(Int16, length, pool)
      when .int32?, .date32?
        fill_primitive(Int32, length, pool)
      when .int64?, .timestamp?, .duration?
        fill_primitive(Int64, length, pool)
      when .uint8?
        fill_primitive(UInt8, length, pool)
      when .uint16?
        fill_primitive(UInt16, length, pool)
      when .uint32?
        fill_primitive(UInt32, length, pool)
      when .uint64?
        fill_primitive(UInt64, length, pool)
      when .float32?
        fill_primitive(Float32, length, pool)
      when .float64?
        fill_primitive(Float64, length, pool)
      when .utf8_view?
        if @value.nil?
          Arrow::Utf8ViewArray.from_nullable(Array(String?).new(length, nil), pool: pool)
        else
          Arrow::Utf8ViewArray.from_values(Array(String).new(length, @value.as(String)), pool: pool)
        end
      when .binary_view?
        if @value.nil?
          Arrow::BinaryViewArray.from_nullable(Array(Bytes?).new(length, nil), pool: pool)
        else
          val = @value.as(Bytes)
          Arrow::BinaryViewArray.from_values(Array(Bytes).new(length, val), pool: pool)
        end
      when .decimal128?
        fill_decimal128(length, pool)
      when .interval?
        fill_interval(length, pool)
      when .list?
        if @value.nil?
          fill_null_list(length, pool)
        else
          raise UnsupportedError.new("Non-null ScalarValue#to_array not supported for #{@data_type}")
        end
      when .struct?
        if @value.nil?
          fill_null_struct(length, pool)
        else
          raise UnsupportedError.new("Non-null ScalarValue#to_array not supported for #{@data_type}")
        end
      when .map?
        if @value.nil?
          fill_null_map(length, pool)
        else
          raise UnsupportedError.new("Non-null ScalarValue#to_array not supported for #{@data_type}")
        end
      when .dictionary?
        if @value.nil?
          fill_null_dictionary(length, pool)
        else
          raise UnsupportedError.new("Non-null ScalarValue#to_array not supported for #{@data_type}")
        end
      else
        raise UnsupportedError.new("ScalarValue#to_array not implemented for #{@data_type}")
      end
    end

    # Returns an O(1)-memory `ConstantArray` wrapping a single-row value.
    def to_constant_array(length : Int32, pool : Arrow::MemoryPool = Arrow::MemoryPool.default) : Arrow::ConstantArray
      Arrow::ConstantArray.new(to_array(1, pool), length)
    end

    # Returns `true` if `other` has the exact same `data_type` and runtime `value`.
    def ==(other : ScalarValue) : Bool
      @data_type == other.data_type && @value == other.value
    end

    def to_s(io : IO) : Nil
      v = @value
      if v.nil?
        io << "NULL"
      elsif v.is_a?(String)
        io << '\'' << v << '\''
      elsif v.is_a?(Int128) && @data_type.decimal128?
        io << Arrow::Decimal128Array.format_i128(v, @data_type.decimal_scale)
      elsif v.is_a?(Bytes)
        io << "0x" << v.hexstring
      else
        io << v
      end
    end

    private def time_unit_ticks_per_second(unit : Arrow::TimeUnit) : Int64
      case unit
      when .second?      then 1_i64
      when .millisecond? then 1_000_i64
      when .microsecond? then 1_000_000_i64
      when .nanosecond?  then 1_000_000_000_i64
      else                    1_000_000_000_i64
      end
    end

    private def rescale_time_unit(
      val : Int64,
      src_unit : Arrow::TimeUnit,
      dst_unit : Arrow::TimeUnit,
    ) : Int64?
      return val if src_unit == dst_unit
      src_tps = time_unit_ticks_per_second(src_unit)
      dst_tps = time_unit_ticks_per_second(dst_unit)
      if dst_tps > src_tps
        factor = dst_tps.tdiv(src_tps)
        return nil if val > Int64::MAX.tdiv(factor) || val < Int64::MIN.tdiv(factor)
        val * factor
      else
        factor = src_tps.tdiv(dst_tps)
        val.tdiv(factor)
      end
    end

    private def rescale_decimal128(
      val : Int128,
      src_scale : Int32,
      dst_scale : Int32,
      max_mag : UInt128,
    ) : Int128?
      neg = val < 0
      mag = neg ? (0_u128 &- val.to_u128!) : val.to_u128!
      diff = dst_scale - src_scale
      if diff > 0
        return nil if diff > 38
        factor = Arrow::Decimal128Array::POW10_U128[diff]
        return nil if mag > (max_mag - 1_u128) // factor
        mag = mag * factor
      elsif diff < 0
        shift = -diff
        if shift > 38
          mag = 0_u128
        else
          mag = mag // Arrow::Decimal128Array::POW10_U128[shift]
        end
      end
      return nil if mag >= max_mag
      neg ? (0_u128 &- mag).to_i128! : mag.to_i128!
    end

    private def fill_primitive(type : T.class, length : Int32, pool : Arrow::MemoryPool) : Arrow::PrimitiveArray(T) forall T
      if @value.nil?
        buf = Arrow::AlignedBuffer.allocate(length.to_i64 * sizeof(T), pool: pool, zero: true)
        vb = if length > 0
               begin
                 Arrow::ValidityBitmap.new_filled(length, false, pool: pool)
               rescue ex
                 buf.release
                 raise ex
               end
             else
               nil
             end
        Arrow::PrimitiveArray(T).new(buf, length, vb, @data_type)
      else
        val = @value.as(T)
        buf = Arrow::AlignedBuffer.allocate(length.to_i64 * sizeof(T), pool: pool, zero: false)
        ptr = buf.as_ptr(T)
        i = 0
        while i < length
          ptr[i] = val
          i += 1
        end
        Arrow::PrimitiveArray(T).new(buf, length, nil, @data_type)
      end
    end

    private def fill_decimal128(length : Int32, pool : Arrow::MemoryPool) : Arrow::Decimal128Array
      if @value.nil?
        buf = Arrow::AlignedBuffer.allocate(length.to_i64 * Arrow::Decimal128Array::BYTE_WIDTH, pool: pool, zero: true)
        vb = if length > 0
               begin
                 Arrow::ValidityBitmap.new_filled(length, false, pool: pool)
               rescue ex
                 buf.release
                 raise ex
               end
             else
               nil
             end
        Arrow::Decimal128Array.new(buf, length, vb, @data_type)
      else
        val = @value.as(Int128)
        buf = Arrow::AlignedBuffer.allocate(length.to_i64 * Arrow::Decimal128Array::BYTE_WIDTH, pool: pool, zero: false)
        ptr = buf.as_ptr(Int128)
        i = 0
        while i < length
          ptr[i] = val
          i += 1
        end
        Arrow::Decimal128Array.new(buf, length, nil, @data_type)
      end
    end

    private def fill_interval(length : Int32, pool : Arrow::MemoryPool) : Arrow::IntervalArray
      unit = @data_type.interval_unit || Arrow::IntervalUnit::MonthDayNano
      bw = @data_type.primitive_byte_width.not_nil!.to_i64
      if @value.nil?
        buf = Arrow::AlignedBuffer.allocate(length.to_i64 * bw, pool: pool, zero: true)
        vb = if length > 0
               begin
                 Arrow::ValidityBitmap.new_filled(length, false, pool: pool)
               rescue ex
                 buf.release
                 raise ex
               end
             else
               nil
             end
        Arrow::IntervalArray.new(buf, length, vb, @data_type)
      else
        iv = @value.as(Arrow::IntervalMonthDayNano)
        buf = Arrow::AlignedBuffer.allocate(length.to_i64 * bw, pool: pool, zero: false)
        case unit
        when .year_month?
          ptr = buf.as_ptr(Int32)
          length.times { |i| ptr[i] = iv.months }
        when .day_time?
          dt_val = Arrow::IntervalDayTime.new(iv.days, iv.nanoseconds.tdiv(1_000_000_i64).to_i32)
          ptr = buf.as_ptr(Arrow::IntervalDayTime)
          length.times { |i| ptr[i] = dt_val }
        when .month_day_nano?
          ptr = buf.as_ptr(Arrow::IntervalMonthDayNano)
          length.times { |i| ptr[i] = iv }
        end
        Arrow::IntervalArray.new(buf, length, nil, @data_type)
      end
    end

    private def fill_null_list(length : Int32, pool : Arrow::MemoryPool) : Arrow::ListArray
      offsets = Arrow::AlignedBuffer.allocate((length.to_i64 + 1) * sizeof(Int32), pool: pool, zero: true)
      vb : Arrow::ValidityBitmap? = nil
      values : Arrow::ColumnArray? = nil
      begin
        vb = length > 0 ? Arrow::ValidityBitmap.new_filled(length, false, pool: pool) : nil
        values = ScalarValue.null(@data_type.list_element_type).to_array(0, pool)
        Arrow::ListArray.new(offsets, values, length, vb, 0, @data_type)
      rescue ex
        values.try(&.release)
        vb.try(&.release)
        offsets.release
        raise ex
      end
    end

    private def fill_null_struct(length : Int32, pool : Arrow::MemoryPool) : Arrow::StructArray
      fields = @data_type.struct_fields
      names = Array(String).new(fields.size) { |i| fields[i][0] }
      children = Array(Arrow::ColumnArray).new(fields.size)
      vb : Arrow::ValidityBitmap? = nil
      begin
        fields.each do |(_, child_dt)|
          children << ScalarValue.null(child_dt).to_array(length, pool)
        end
        vb = length > 0 ? Arrow::ValidityBitmap.new_filled(length, false, pool: pool) : nil
        Arrow::StructArray.new(names, children, length, vb, @data_type)
      rescue ex
        vb.try(&.release)
        children.each(&.release)
        raise ex
      end
    end

    private def fill_null_map(length : Int32, pool : Arrow::MemoryPool) : Arrow::MapArray
      offsets = Arrow::AlignedBuffer.allocate((length.to_i64 + 1) * sizeof(Int32), pool: pool, zero: true)
      vb : Arrow::ValidityBitmap? = nil
      entries : Arrow::StructArray? = nil
      begin
        vb = length > 0 ? Arrow::ValidityBitmap.new_filled(length, false, pool: pool) : nil
        keys = ScalarValue.null(@data_type.map_key_type).to_array(0, pool)
        vals = begin
          ScalarValue.null(@data_type.map_value_type).to_array(0, pool)
        rescue ex
          keys.release
          raise ex
        end
        entries = Arrow::StructArray.new(
          [@data_type.map_key_name, @data_type.map_value_name],
          [keys, vals] of Arrow::ColumnArray,
          0
        )
        Arrow::MapArray.new(offsets, entries, length, vb, 0, @data_type)
      rescue ex
        entries.try(&.release)
        vb.try(&.release)
        offsets.release
        raise ex
      end
    end

    private def fill_null_dictionary(length : Int32, pool : Arrow::MemoryPool) : Arrow::DictionaryArray
      keys_buf = Arrow::AlignedBuffer.allocate(length.to_i64 * sizeof(Int32), pool: pool, zero: true)
      keys = Arrow::Int32Array.new(keys_buf, length, nil)
      values : Arrow::ColumnArray? = nil
      vb : Arrow::ValidityBitmap? = nil
      begin
        values = ScalarValue.null(@data_type.dict_value_type).to_array(0, pool)
        vb = length > 0 ? Arrow::ValidityBitmap.new_filled(length, false, pool: pool) : nil
        Arrow::DictionaryArray.new(keys, values, vb, @data_type)
      rescue ex
        vb.try(&.release)
        values.try(&.release)
        keys.release
        raise ex
      end
    end
  end
end
