module Querious
  enum BinaryOp : UInt8
    Add
    Sub
    Mul
    Div
    Eq
    Neq
    Lt
    Lte
    Gt
    Gte
    And
    Or

    def arithmetic? : Bool
      add? || sub? || mul? || div?
    end

    def comparison? : Bool
      eq? || neq? || lt? || lte? || gt? || gte?
    end

    def logical? : Bool
      and? || or?
    end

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

    def to_s(io : IO) : Nil
      io << symbol
    end
  end

  enum JoinType : UInt8
    Inner
    Left
    Right
    Full
    LeftSemi
    LeftAnti
  end
end
