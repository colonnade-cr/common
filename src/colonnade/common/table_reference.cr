module Colonnade
  # Structured identifier for a table/source: `table`, `schema.table`, or
  # `catalog.schema.table`.
  #
  # ```
  # ref = Colonnade::TableReference.parse("warehouse.analytics.events")
  # ref.catalog # => "warehouse"
  # ref.schema  # => "analytics"
  # ref.table   # => "events"
  # ref.to_s    # => "warehouse.analytics.events"
  # ```
  struct TableReference
    # Optional catalog name (3-part references).
    getter catalog : String?
    # Optional schema/namespace name (2- or 3-part references).
    getter schema : String?
    # Unqualified table name.
    getter table : String

    # Parses a 1-, 2-, or 3-part dot-delimited table reference string.
    # Raises `ArgumentError` if `raw` contains more than 3 dot-separated segments.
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

    # Creates a `TableReference` from explicit table, optional schema, and optional catalog parts.
    def initialize(@table : String, @schema : String? = nil, @catalog : String? = nil)
    end

    # Returns `true` when catalog, schema, and table names all match `other`.
    def ==(other : TableReference) : Bool
      @catalog == other.catalog && @schema == other.schema && @table == other.table
    end

    # Formats this reference as `table`, `schema.table`, or `catalog.schema.table`.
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
