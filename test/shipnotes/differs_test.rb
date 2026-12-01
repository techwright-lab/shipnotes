# frozen_string_literal: true

require "test_helper"

class DiffersTest < Minitest::Test
  def config(data = {}) = Shipnotes::Config.new(root: @root, data: data)

  def setup
    super
    @root = project_dir
  end

  def test_resolves_the_built_in_differs
    assert_same Shipnotes::Differs::Openapi, Shipnotes::Differs.resolve("openapi", config)
    assert_same Shipnotes::Differs::McpTools, Shipnotes::Differs.resolve("mcp_tools", config)
  end

  def test_resolves_a_custom_differ_loaded_through_require
    write(@root, "lib/differs/graphql_differ.rb", <<~RUBY)
      module ShipnotesTestGraphqlDiffer
        def self.call(base, head, _options = {})
          [ Shipnotes::Finding.new(subject: "schema", breaking: base != head, internal: false, message: "changed") ]
        end
      end
    RUBY

    differ = Shipnotes::Differs.resolve("ShipnotesTestGraphqlDiffer", config("require" => [ "lib/differs/graphql_differ.rb" ]))

    assert_equal [ true ], differ.call("a", "b", {}).map(&:breaking)
  end

  def test_unknown_differ_names_the_choices
    error = assert_raises(Shipnotes::Error) { Shipnotes::Differs.resolve("ShipnotesNoSuchDiffer", config) }

    assert_equal "unknown differ ShipnotesNoSuchDiffer; use openapi or mcp_tools, or a class loaded through `require`", error.message
  end

  def test_a_lowercase_unknown_name_is_also_unknown
    error = assert_raises(Shipnotes::Error) { Shipnotes::Differs.resolve("graphql", config) }

    assert_match(/\Aunknown differ graphql;/, error.message)
  end

  def test_a_constant_that_cannot_be_called_is_rejected
    error = assert_raises(Shipnotes::Error) { Shipnotes::Differs.resolve("Comparable", config) }

    assert_equal "differ Comparable must respond to call(base, head, options)", error.message
  end
  def test_a_require_file_that_fails_to_load_is_named
    error = assert_raises(Shipnotes::Error) { Shipnotes::Differs.resolve("Missing", config("require" => [ "missing.rb" ])) }
    assert_includes error.message, "could not load missing.rb from `require`: LoadError"
    write(@root, "broken.rb", "UndefinedConstantInShipnotesTest\n")
    error = assert_raises(Shipnotes::Error) { Shipnotes::Differs.resolve("Broken", config("require" => [ "broken.rb" ])) }
    assert_includes error.message, "could not load broken.rb from `require`: NameError"
  end
end
