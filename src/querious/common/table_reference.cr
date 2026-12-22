module Querious
  # Structured identifier for a table/source: `table`, `schema.table`, or
  # `catalog.schema.table`.
  struct TableReference
    getter catalog : String?
    getter schema : String?
    getter table : String

    def self.parse(raw : String) : TableReference
      parts = raw.split('.')
      case parts.size
      when 1 then new(parts[0])
      when 2 then new(parts[1], schema: parts[0])
      when 3 then new(parts[2], schema: parts[1], catalog: parts[0])
      else
        raise ArgumentError.new("Invalid table reference: #{raw.inspect}")
      end
    end

    def initialize(@table : String, @schema : String? = nil, @catalog : String? = nil)
    end

    def ==(other : TableReference) : Bool
      @catalog == other.catalog && @schema == other.schema && @table == other.table
    end

    def to_s(io : IO) : Nil
      if c = @catalog
        io << c << '.'
      end
      if s = @schema
        io << s << '.'
      end
      io << @table
    end
  end
end
