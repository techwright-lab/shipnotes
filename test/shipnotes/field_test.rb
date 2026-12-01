# frozen_string_literal: true

require "test_helper"

class FieldTest < Minitest::Test
  def field(type, name: "f", values: [])
    Shipnotes::Field.new(name: name, type: type, required: false, values: values, default: nil, description: nil)
  end

  def test_blank_covers_nil_empty_and_whitespace_but_not_false_or_zero
    [ nil, "", "  \n", [], {} ].each { |value| assert Shipnotes::Field.blank?(value), value.inspect }
    [ false, 0, "x", [ "" ] ].each { |value| refute Shipnotes::Field.blank?(value), value.inspect }
  end

  def test_date_accepts_only_real_iso_dates_as_strings
    assert Shipnotes::Field.date?("2024-02-29")
    refute Shipnotes::Field.date?("2026-02-30")
    refute Shipnotes::Field.date?("2026-2-1")
    refute Shipnotes::Field.date?("2026-01-01T00:00")
    refute Shipnotes::Field.date?(Date.new(2026, 1, 1))
  end

  def test_string_and_text_need_a_string
    assert_empty field("string").errors("hi")
    assert_equal [ "f must be a string" ], field("text").errors(3)
  end

  def test_enum_needs_one_of_its_values
    kind = field("enum", name: "kind", values: %w[added fixed])

    assert_empty kind.errors("fixed")
    assert_equal [ "kind must be one of added, fixed" ], kind.errors("other")
  end

  def test_list_needs_distinct_strings_from_its_values
    tags = field("list", name: "tags", values: %w[api app])

    assert_empty tags.errors(%w[api app])
    assert_equal [ "tags must be a non-empty list of api, app" ], tags.errors("api")
    assert_equal [ "tags must be a non-empty list of api, app" ], tags.errors([ 1 ])
    assert_equal [ "tags lists a value twice" ], tags.errors(%w[api api])
    assert_equal [ "tags has unknown values: web (allowed: api, app)" ], tags.errors(%w[api web])
  end

  def test_open_list_accepts_any_strings
    free = field("list", name: "tags")

    assert_empty free.errors(%w[anything at all])
    assert_equal [ "tags must be a non-empty list" ], free.errors([])
  end

  def test_date_and_boolean_errors
    assert_equal [ "f must be a YYYY-MM-DD date" ], field("date").errors("tomorrow")
    assert_empty field("boolean").errors(false)
    assert_equal [ "f must be true or false" ], field("boolean").errors("yes")
  end

  def test_coerce_turns_typed_text_into_stored_values
    assert_equal %w[a b c], field("list").coerce(" a, b,, c ")
    assert_equal [ true, true, true, true, false ], %w[true Yes y 1 no].map { |text| field("boolean").coerce(text) }
    assert_equal "Add search", field("string").coerce("  Add search \n")
  end
end
