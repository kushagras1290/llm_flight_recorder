# frozen_string_literal: true

require "test_helper"

class TapeTest < ActiveSupport::TestCase
  def tape(*results)
    FlightRecorder::Tape.new(results.map { |result| { "name" => "find", "arguments" => { "q" => 1 }, "result" => result } })
  end

  test "repeated calls play in order and the last result repeats" do
    tape = tape("a", "b")
    assert_equal %w[a b b], Array.new(3) { tape.play("find", { q: 1 }) }
    assert_nil tape.divergence
  end

  test "keeps the first divergence" do
    tape = tape("a")
    assert_nil tape.play("find", { q: 2 })
    assert_nil tape.play("drop", {})
    assert_equal({ "name" => "find", "arguments" => { "q" => 2 } }, tape.divergence)
  end

  test "the order of argument keys does not matter" do
    tape = FlightRecorder::Tape.new([ { "name" => "f", "arguments" => { "a" => 1, "b" => 2 }, "result" => "ok" } ])
    assert_equal "ok", tape.play(:f, { b: 2, a: 1 })
  end

  test "an empty result is not a divergence" do
    assert_equal "", tape("").play("find", { q: 1 })
  end
end
