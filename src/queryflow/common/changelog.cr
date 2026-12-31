module QueryFlow
  # Row-level changelog operation kind (Flink Dynamic Tables / RisingWave / DBSP Z-set style).
  #
  # Positive values (`Insert`, `UpdateAfter`) add rows (`+1` weight);
  # negative values (`UpdateBefore`, `Delete`) retract rows (`-1` weight).
  #
  # ```
  # op = QueryFlow::ChangelogOp::UpdateBefore
  # op.tag      # => "-U"
  # op.sign     # => -1_i8
  # op.retract? # => true
  # ```
  enum ChangelogOp : Int8
    # New row insertion (`+I`, weight `+1`).
    Insert = 1_i8
    # Post-image of an updated row (`+U`, weight `+1`).
    UpdateAfter = 2_i8
    # Pre-image retraction of an updated row (`-U`, weight `-1`).
    UpdateBefore = -2_i8
    # Row deletion retraction (`-D`, weight `-1`).
    Delete = -1_i8

    # Returns the Z-set weight sign (`1_i8` for additions, `-1_i8` for retractions).
    @[AlwaysInline]
    def sign : Int8
      value > 0_i8 ? 1_i8 : -1_i8
    end

    # Returns `true` for additive operations (`Insert` or `UpdateAfter`).
    @[AlwaysInline]
    def positive? : Bool
      value > 0_i8
    end

    # Returns `true` for retractive operations (`UpdateBefore` or `Delete`).
    @[AlwaysInline]
    def retract? : Bool
      value < 0_i8
    end

    # Returns the canonical two-character changelog tag (`"+I"`, `"+U"`, `"-U"`, `"-D"`).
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
