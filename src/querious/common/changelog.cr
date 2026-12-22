module Querious
  # Row-level changelog operation kind (Flink Dynamic Tables / RisingWave / DBSP Z-set style).
  #
  # Positive values (`Insert`, `UpdateAfter`) add rows (+1 weight);
  # negative values (`UpdateBefore`, `Delete`) retract rows (-1 weight).
  enum ChangelogOp : Int8
    Insert       =  1_i8 # +I
    UpdateAfter  =  2_i8 # +U
    UpdateBefore = -2_i8 # -U
    Delete       = -1_i8 # -D

    @[AlwaysInline]
    def sign : Int8
      value > 0_i8 ? 1_i8 : -1_i8
    end

    @[AlwaysInline]
    def positive? : Bool
      value > 0_i8
    end

    @[AlwaysInline]
    def retract? : Bool
      value < 0_i8
    end

    def tag : String
      case self
      when .insert?        then "+I"
      when .update_after?  then "+U"
      when .update_before? then "-U"
      when .delete?        then "-D"
      else                      to_s
      end
    end
  end

  # Controls when a streaming `HashAggregateExec` emits results.
  enum EmitMode : UInt8
    # Emit once at EndOfStream (bounded batch aggregation).
    Final
    # Emit closed event-time windows when Watermark passes window_end (`TUMBLE` / `HOP`).
    OnWatermark
    # Emit incremental changelog updates (`+I`, `-U`, `+U`, `-D`) on every batch (`EMIT CHANGES`).
    Changes
  end
end
