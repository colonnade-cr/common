require "./spec_helper"

describe "QueryFlow::FlatGroupTable.open" do
  it "releases off-GC buffers automatically on normal exit and exception" do
    pool = Arrow::MemoryPool.new
    count = QueryFlow::FlatGroupTable.open(pool: pool) do |table|
      k1 = "us-east".to_slice
      k2 = "eu-west".to_slice
      table.find_or_insert(k1.to_unsafe, k1.size, 1_u64)
      table.find_or_insert(k2.to_unsafe, k2.size, 2_u64)
      pool.used_bytes.should be > 0
      table.group_count
    end
    count.should eq(2)
    pool.used_bytes.should eq(0)

    expect_raises(Exception, "boom") do
      QueryFlow::FlatGroupTable.open(pool: pool) do |table|
        k = "k".to_slice
        table.find_or_insert(k.to_unsafe, k.size, 3_u64)
        raise "boom"
      end
    end
    pool.used_bytes.should eq(0)
  end
end
