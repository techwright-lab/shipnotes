# frozen_string_literal: true

require "test_helper"

class McpToolsDifferTest < Minitest::Test
  def tool(name, input: {}, output: nil, description: "Does #{name}")
    { "name" => name, "description" => description,
      "inputSchema" => { "type" => "object", "properties" => input } }.merge(output ? { "outputSchema" => output } : {})
  end

  def diff(base, head) = Shipnotes::Differs::McpTools.call(JSON.generate(base), JSON.generate(head))

  def summary(findings) = findings.map { |finding| [ finding.breaking, finding.subject, finding.message ] }

  def test_identical_catalogs_have_no_findings
    catalog = { "tools" => [ tool("search", input: { "q" => { "type" => "string" } }) ] }

    assert_empty diff(catalog, catalog)
  end

  def test_removed_tool_breaks_and_added_tool_does_not
    findings = diff({ "tools" => [ tool("search"), tool("legacy") ] }, { "tools" => [ tool("search"), tool("fetch") ] })

    assert_equal [ [ true, "legacy", "tool removed" ], [ false, "fetch", "tool added" ] ], summary(findings)
    refute findings.any?(&:internal)
  end

  def test_accepts_a_bare_list_of_tools
    assert_equal [ [ false, "fetch", "tool added" ] ], summary(diff([ tool("search") ], [ tool("search"), tool("fetch") ]))
  end

  def test_input_and_output_schema_changes_are_compared_from_the_callers_side
    base = [ tool("search", input: { "q" => { "type" => "string" } },
                            output: { "type" => "object", "properties" => { "hits" => { "type" => "array" } }, "required" => [ "hits" ] }) ]
    head = [ tool("search", input: { "q" => { "type" => "string" }, "page" => { "type" => "integer" } },
                            output: { "type" => "object", "properties" => { "hits" => { "type" => "array" } } }) ]

    assert_equal [ [ true, "search", "output.hits is no longer always present" ], [ false, "search", "input.page added" ] ], summary(diff(base, head))
  end

  def test_documentation_changes_are_named_and_not_breaking
    base = [ tool("search").merge("title" => "Search") ]
    head = [ tool("search", description: "Searches pages").merge("title" => "Find", "annotations" => { "readOnlyHint" => true }) ]

    assert_equal [ [ false, "search", "title, description, annotations changed" ] ], summary(diff(base, head))
  end

  def test_breaking_findings_come_first_then_by_subject
    base = [ tool("alpha"), tool("beta"), tool("zeta", input: { "q" => { "type" => "string" } }) ]
    head = [ tool("alpha", description: "new words"), tool("zeta"), tool("gamma") ]

    assert_equal [ [ true, "beta", "tool removed" ], [ true, "zeta", "input.q removed" ],
                   [ false, "alpha", "description changed" ], [ false, "gamma", "tool added" ] ], summary(diff(base, head))
  end

  def test_rejects_a_catalog_that_is_not_a_tool_list
    error = assert_raises(Shipnotes::Error) { diff({ "tools" => { "search" => {} } }, []) }

    assert_equal "an MCP tool catalog must be a list of tools or {\"tools\": [...]}", error.message
  end
  def test_an_invalid_catalog_is_an_error_not_a_crash
    error = assert_raises(Shipnotes::Error) { Shipnotes::Differs::McpTools.call("{", "[]") }
    assert_includes error.message, "the base MCP tool catalog is not valid JSON"
    error = assert_raises(Shipnotes::Error) { diff([ tool("search") ], [ { "description" => "no name" } ]) }
    assert_includes error.message, "every MCP tool needs a name"
  end

  def test_declaring_an_output_schema_is_not_breaking
    output = { "type" => "object", "properties" => { "hits" => { "type" => "array" } } }

    findings = diff([ tool("search") ], [ tool("search", output: output) ])

    assert_equal [ [ false, "search", "output.hits added" ] ], summary(findings)
  end
end
