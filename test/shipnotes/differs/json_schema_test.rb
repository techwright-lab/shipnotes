# frozen_string_literal: true

require "test_helper"

class JsonSchemaDifferTest < Minitest::Test
  def diff(old, new, input:, internal: false)
    Shipnotes::Differs::JsonSchema.call("search", old, new, input: input, path: input ? "input" : "output", internal: internal)
  end

  def summary(findings) = findings.map { |finding| [ finding.breaking, finding.message ] }

  def object(properties, required: []) = { "type" => "object", "properties" => properties, "required" => required }

  def test_identical_schemas_have_no_findings
    schema = object({ "q" => { "type" => "string" } }, required: [ "q" ])

    assert_empty diff(schema, schema, input: true)
  end

  def test_type_change_breaks_either_way
    assert_equal [ [ true, "input.q type changed from \"string\" to \"integer\"" ] ],
                 summary(diff(object({ "q" => { "type" => "string" } }), object({ "q" => { "type" => "integer" } }), input: true))
  end

  def test_input_newly_required_field_breaks
    old = object({ "q" => { "type" => "string" }, "limit" => { "type" => "integer" } })
    new = object({ "q" => { "type" => "string" }, "limit" => { "type" => "integer" } }, required: [ "limit" ])

    assert_equal [ [ true, "input.limit is now required" ] ], summary(diff(old, new, input: true))
  end

  def test_input_added_required_property_reports_only_that_it_is_required
    old = object({ "q" => { "type" => "string" } })
    new = object({ "q" => { "type" => "string" }, "page" => { "type" => "integer" } }, required: [ "page" ])

    assert_equal [ [ true, "input.page is now required" ] ], summary(diff(old, new, input: true))
  end

  def test_added_optional_property_does_not_break
    old = object({ "q" => { "type" => "string" } })
    new = object({ "q" => { "type" => "string" }, "page" => { "type" => "integer" } })

    assert_equal [ [ false, "input.page added" ] ], summary(diff(old, new, input: true))
    assert_equal [ [ false, "output.page added" ] ], summary(diff(old, new, input: false))
  end

  def test_removed_property_breaks_either_way
    old = object({ "q" => { "type" => "string" }, "page" => { "type" => "integer" } })
    new = object({ "q" => { "type" => "string" } })

    assert_equal [ [ true, "input.page removed" ] ], summary(diff(old, new, input: true))
    assert_equal [ [ true, "output.page removed" ] ], summary(diff(old, new, input: false))
  end

  def test_input_enum_narrowed_or_introduced_breaks_but_widened_does_not
    sort = ->(values) { object({ "sort" => { "type" => "string", "enum" => values }.compact }) }

    assert_equal [ [ true, "input.sort no longer accepts \"oldest\"" ] ], summary(diff(sort.call(%w[newest oldest]), sort.call(%w[newest]), input: true))
    assert_equal [ [ true, "input.sort now restricts values to an enum" ] ], summary(diff(sort.call(nil), sort.call(%w[newest]), input: true))
    assert_equal [ [ false, "input.sort documentation changed" ] ], summary(diff(sort.call(%w[newest]), sort.call(%w[newest oldest]), input: true))
  end

  def test_output_enum_widened_breaks_but_narrowed_does_not
    status = ->(values) { object({ "status" => { "type" => "string", "enum" => values } }) }

    assert_equal [ [ true, "output.status may return \"archived\"" ] ],
                 summary(diff(status.call(%w[open closed]), status.call(%w[open closed archived]), input: false))
    assert_equal [ [ false, "output.status documentation changed" ] ],
                 summary(diff(status.call(%w[open closed]), status.call(%w[open]), input: false))
  end

  def test_output_field_no_longer_required_breaks
    old = object({ "id" => { "type" => "string" } }, required: [ "id" ])
    new = object({ "id" => { "type" => "string" } })

    assert_equal [ [ true, "output.id is no longer always present" ] ], summary(diff(old, new, input: false))
    assert_empty summary(diff(new, old, input: false)).select(&:first)
  end

  def test_input_field_no_longer_required_does_not_break
    old = object({ "q" => { "type" => "string" } }, required: [ "q" ])
    new = object({ "q" => { "type" => "string" } })

    assert_empty summary(diff(old, new, input: true)).select(&:first)
  end

  def test_nested_properties_and_array_items_carry_their_path
    old = object({ "filter" => object({ "tag" => { "type" => "string" } }),
                  "ids" => { "type" => "array", "items" => { "type" => "string" } } })
    new = object({ "filter" => object({ "tag" => { "type" => "integer" } }),
                  "ids" => { "type" => "array", "items" => { "type" => "integer" } } })

    assert_equal [ [ true, "input.filter.tag type changed from \"string\" to \"integer\"" ],
                   [ true, "input.ids[] type changed from \"string\" to \"integer\"" ] ],
                 summary(diff(old, new, input: true))
  end

  def test_description_only_change_is_documentation
    old = object({ "q" => { "type" => "string", "description" => "Query" } })
    new = object({ "q" => { "type" => "string", "description" => "Search query" } })

    assert_equal [ [ false, "input.q documentation changed" ] ], summary(diff(old, new, input: true))
  end

  def test_missing_schema_counts_as_empty
    assert_equal [ [ true, "input type changed from \"object\" to nil" ], [ true, "input.q removed" ] ],
                 summary(diff(object({ "q" => { "type" => "string" } }), nil, input: true))
  end

  def test_findings_carry_subject_and_internal_flag
    finding = diff(object({}), object({ "q" => { "type" => "string" } }), input: true, internal: true).first

    assert_equal "search", finding.subject
    assert finding.internal
    assert_equal "change [internal] search: input.q added", finding.to_s
  end
end
