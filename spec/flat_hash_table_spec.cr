require "./spec_helper"

private def insert(table : QueryFlow::FlatGroupTable, text : String) : Nil
  bytes = text.to_slice
  table.find_or_insert_utf8(bytes.to_unsafe, bytes.size, text.hash)
end

private def keys(table : QueryFlow::FlatGroupTable) : Array(String?)
  column = table.decode_keys([Arrow::DataType.utf8] of Arrow::DataType).first.as(Arrow::Utf8ViewArray)
  Array.new(column.length) { |i| column[i] }
ensure
  column.try(&.release)
end

describe QueryFlow::FlatGroupTable do
  it "decodes its keys up to the end of the last one, also between insertions" do
    table = QueryFlow::FlatGroupTable.new
    begin
      expected = [] of String?
      # Around the sizes at which the buffers are full.
      200.times do |i|
        text = i.odd? ? "key #{i}" : "a longer key that is not stored inline #{i}"
        insert(table, text)
        expected << text
        keys(table).should eq(expected)
      end
      insert(table, "key 1")
      table.group_count.should eq(200)
      insert(table, "")
      keys(table).last.should eq("")
    ensure
      table.release
    end
  end
end
