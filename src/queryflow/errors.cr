require "arrow"

# Shared QueryFlow domain types, error hierarchy, streaming changelog enums,
# typed scalar literals, and off-GC hash tables built on Apache Arrow.
#
# ```
# require "queryflow-common"
#
# ref = QueryFlow::TableReference.parse("warehouse.public.events")
# scalar = QueryFlow::ScalarValue.from(42_i64).cast_to(Arrow::DataType.float64)
# puts "#{ref}: #{scalar}"
# ```
module QueryFlow
  # Base exception class for QueryFlow query planning, execution, and storage errors.
  class Error < Exception
  end

  # Raised when a hash aggregation or distinct operator exceeds the configured
  # `max_groups` cardinality guard.
  class CardinalityLimitError < Error
    # Observed group count that breached the limit.
    getter group_count : Int64
    # Configured maximum allowed number of distinct groups.
    getter max_groups : Int64

    # Creates a cardinality limit error with explicit `group_count` and `max_groups`.
    def initialize(@group_count : Int64, @max_groups : Int64, message : String? = nil)
      super(message || "Cardinality limit exceeded: #{@group_count} groups exceeds max_groups #{@max_groups}")
    end

    # Creates a cardinality limit error with a custom message.
    def initialize(message : String)
      @group_count = 0_i64
      @max_groups = 0_i64
      super(message)
    end
  end

  # Alias for `Arrow::MemoryLimitError`.
  alias MemoryLimitError = Arrow::MemoryLimitError
  # Alias for `Arrow::TypeError`.
  alias TypeError = Arrow::TypeError
  # Alias for `Arrow::SchemaError`.
  alias SchemaError = Arrow::SchemaError
  # Alias for `Arrow::CastError`.
  alias CastError = Arrow::CastError
  # Alias for `Arrow::ArithmeticError`.
  alias ArithmeticError = Arrow::ArithmeticError
  # Alias for `Arrow::IndexOutOfBoundsError`.
  alias IndexOutOfBoundsError = Arrow::IndexOutOfBoundsError
  # Alias for `Arrow::UnsupportedError`.
  alias UnsupportedError = Arrow::UnsupportedError
end
