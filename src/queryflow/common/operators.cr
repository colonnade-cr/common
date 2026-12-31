module QueryFlow
  # Core binary arithmetic, comparison, and boolean operators shared across
  # logical expressions, physical expressions, and predicate pushdown.
  #
  # ```
  # op = QueryFlow::BinaryOp::Gte
  # op.comparison? # => true
  # op.symbol      # => ">="
  # ```
  enum BinaryOp : UInt8
    # Addition (`+`).
    Add
    # Subtraction (`-`).
    Sub
    # Multiplication (`*`).
    Mul
    # Division (`/`).
    Div
    # Equality (`=`).
    Eq
    # Inequality (`!=`).
    Neq
    # Less than (`<`).
    Lt
    # Less than or equal (`<=`).
    Lte
    # Greater than (`>`).
    Gt
    # Greater than or equal (`>=`).
    Gte
    # Logical conjunction (`AND`).
    And
    # Logical disjunction (`OR`).
    Or

    # Returns `true` for `+`, `-`, `*`, or `/`.
    def arithmetic? : Bool
      add? || sub? || mul? || div?
    end

    # Returns `true` for `=`, `!=`, `<`, `<=`, `>`, or `>=`.
    def comparison? : Bool
      eq? || neq? || lt? || lte? || gt? || gte?
    end

    # Returns `true` for `AND` or `OR`.
    def logical? : Bool
      and? || or?
    end

    # Returns the SQL operator symbol string (e.g. `"+"`, `">="`, `"AND"`).
    def symbol : String
      case self
      when .add? then "+"
      when .sub? then "-"
      when .mul? then "*"
      when .div? then "/"
      when .eq?  then "="
      when .neq? then "!="
      when .lt?  then "<"
      when .lte? then "<="
      when .gt?  then ">"
      when .gte? then ">="
      when .and? then "AND"
      when .or?  then "OR"
      else            to_s
      end
    end

    # Writes `#symbol` to `io`.
    def to_s(io : IO) : Nil
      io << symbol
    end
  end

  # Relational join semantics supported by logical and physical join operators.
  enum JoinType : UInt8
    # Emits only matching left/right pairs (`INNER JOIN`).
    Inner
    # Emits all left rows, null-padding unmatched right columns (`LEFT OUTER JOIN`).
    Left
    # Emits all right rows, null-padding unmatched left columns (`RIGHT OUTER JOIN`).
    Right
    # Emits all matching pairs plus unmatched left and right rows (`FULL OUTER JOIN`).
    Full
    # Emits left rows that have at least one match on the right (`LEFT SEMI JOIN`).
    LeftSemi
    # Emits left rows that have no match on the right (`LEFT ANTI JOIN`).
    LeftAnti
  end
end
