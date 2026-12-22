require "arrow"

module Querious
  class Error < Exception
  end

  class CardinalityLimitError < Error
    getter group_count : Int64
    getter max_groups : Int64

    def initialize(@group_count : Int64, @max_groups : Int64, message : String? = nil)
      super(message || "Cardinality limit exceeded: #{@group_count} groups exceeds max_groups #{@max_groups}")
    end

    def initialize(message : String)
      @group_count = 0_i64
      @max_groups = 0_i64
      super(message)
    end
  end

  alias MemoryLimitError = Arrow::MemoryLimitError
  alias TypeError = Arrow::TypeError
  alias SchemaError = Arrow::SchemaError
  alias CastError = Arrow::CastError
  alias ArithmeticError = Arrow::ArithmeticError
  alias IndexOutOfBoundsError = Arrow::IndexOutOfBoundsError
  alias UnsupportedError = Arrow::UnsupportedError
end
