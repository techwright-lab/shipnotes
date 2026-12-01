# frozen_string_literal: true

require "test_helper"

class EntryWriterTest < Minitest::Test
  KINDS = "added|changed|deprecated|removed|fixed|security"

  def setup
    super
    @root = project_dir
  end

  def config = Shipnotes::Config.load(@root)

  def writer(input: "", interactive: false)
    @output = StringIO.new
    Shipnotes::EntryWriter.new(config, input: StringIO.new(input), output: @output, interactive: interactive)
  end

  def saved(relative) = YAML.safe_load_file(File.join(@root, relative))

  def test_writes_the_entry_under_a_slug_of_its_title
    relative = writer.call(values: { title: "Add search, for everyone!", kind: "added", body: "  A box.  " })

    assert_equal "changelog/unreleased/add-search-for-everyone.yml", relative
    assert_equal({ "title" => "Add search, for everyone!", "kind" => "added", "body" => "A box." }, saved(relative))
  end

  def test_slug_is_capped_without_a_trailing_dash_and_never_empty
    long = writer.call(values: { title: "#{'a' * 59} bcd", kind: "fixed" })
    symbols = writer.call(values: { title: "!!!", kind: "fixed" })

    assert_equal "changelog/unreleased/#{'a' * 59}.yml", long
    assert_equal "changelog/unreleased/change.yml", symbols
  end

  def test_slug_taken_by_an_unreleased_or_released_entry_gets_a_number
    write_yaml(@root, "changelog/releases/1.0.0.yml", { "release" => "1.0.0", "date" => "2026-01-01", "version" => "1.0.0",
                                                        "entries" => [ { "id" => "fix-login", "title" => "Fix login", "kind" => "fixed" } ] })

    assert_equal "changelog/unreleased/fix-login-2.yml", writer.call(values: { title: "Fix login", kind: "fixed" })
    assert_equal "changelog/unreleased/fix-login-3.yml", writer.call(values: { title: "Fix login", kind: "fixed" })
  end

  def test_explicit_slug
    assert_equal "changelog/unreleased/search.yml", writer.call(values: { title: "Add search", kind: "added" }, slug: "search")

    error = assert_raises(Shipnotes::EntryWriter::Error) { writer.call(values: { title: "Again", kind: "added" }, slug: "search") }
    assert_equal "changelog/unreleased/search.yml already exists", error.message

    error = assert_raises(Shipnotes::EntryWriter::Error) { writer.call(values: { title: "x", kind: "added" }, slug: "Bad Slug") }
    assert_equal "slug \"Bad Slug\" must be lowercase letters, digits and -", error.message
  end

  def test_missing_required_fields_name_the_flags_to_pass
    error = assert_raises(Shipnotes::EntryWriter::Error) { writer.call(values: { body: "only a body" }) }

    assert_equal "missing required fields: title, kind\n  pass --title TEXT --kind #{KINDS}", error.message
    assert_empty Dir.glob(File.join(@root, "changelog/unreleased/*.yml"))
  end

  def test_flag_placeholders_follow_the_field_type
    write_yaml(@root, ".shipnotes.yml", { "fields" => { "title" => { "required" => true }, "kind" => { "type" => "enum", "values" => [ "x" ] },
                                                         "ship_date" => { "type" => "date", "required" => true },
                                                         "tags" => { "type" => "list", "required" => true },
                                                         "public" => { "type" => "boolean", "required" => true } },
                                          "versioning" => { "bump" => {} } })

    error = assert_raises(Shipnotes::EntryWriter::Error) { writer.call(values: { title: "T" }) }
    assert_equal "missing required fields: ship_date, tags, public\n  pass --ship-date YYYY-MM-DD --tags a,b --public true|false",
                 error.message
  end

  def test_unknown_fields_are_rejected
    error = assert_raises(Shipnotes::EntryWriter::Error) { writer.call(values: { title: "T", kind: "added", owner: "me" }) }

    assert_equal "unknown fields: owner", error.message
  end

  def test_invalid_values_list_every_schema_error
    error = assert_raises(Shipnotes::EntryWriter::Error) { writer.call(values: { title: "T", kind: "improved", bump: "huge" }) }

    assert_equal "the entry is not valid:\n  kind must be one of added, changed, deprecated, removed, fixed, security\n" \
                 "  bump must be one of major, minor, patch, none", error.message
  end

  def test_string_values_are_coerced_and_defaults_filled
    write_yaml(@root, ".shipnotes.yml", { "surfaces" => { "api" => { "paths" => [ "api/**" ] }, "app" => { "paths" => [ "app/**" ] } },
                                          "fields" => { "title" => { "required" => true },
                                                        "kind" => { "type" => "enum", "values" => %w[added fixed] },
                                                        "audience" => { "type" => "enum", "values" => %w[public internal], "default" => "public" } } })

    relative = writer.call(values: { "title" => "T", "kind" => "added", "surfaces" => "api, app" })

    assert_equal({ "title" => "T", "kind" => "added", "audience" => "public", "surfaces" => %w[api app] }, saved(relative))
  end

  def test_interactive_asks_for_each_missing_field
    w = writer(input: "Add search\n2\nA search box.\n", interactive: true)

    relative = w.call

    assert_equal({ "title" => "Add search", "kind" => "changed", "body" => "A search box." }, saved(relative))
    prompts = @output.string
    assert_includes prompts, "title (One line that names the change): "
    assert_includes prompts, "kind [added, changed, deprecated, removed, fixed, security]: "
    assert_includes prompts, "body (Details for the reader) (optional): "
    refute_includes prompts, "bump"
  end

  def test_interactive_skips_fields_given_as_values
    relative = writer(input: "fixed\n\n", interactive: true).call(values: { title: "Fix login" })

    assert_equal({ "title" => "Fix login", "kind" => "fixed" }, saved(relative))
    refute_includes @output.string, "title"
  end

  def test_interactive_repeats_a_question_until_the_answer_is_valid
    relative = writer(input: "\nAdd search\nimproved\n9\nadded\n\n", interactive: true).call

    assert_equal "added", saved(relative)["kind"]
    assert_includes @output.string, "  title is required\n"
    assert_includes @output.string, "  kind must be one of added, changed, deprecated, removed, fixed, security\n"
    assert_equal 2, @output.string.scan("  kind must be one of").size
  end

  def test_interactive_end_of_input_falls_back_to_defaults_and_reports_what_is_missing
    error = assert_raises(Shipnotes::EntryWriter::Error) { writer(input: "Add search\n", interactive: true).call }

    assert_equal "missing required fields: kind\n  pass --kind #{KINDS}", error.message
  end

  def test_interactive_list_prompt_and_default
    write_yaml(@root, ".shipnotes.yml", { "surfaces" => { "api" => { "paths" => [ "api/**" ] }, "app" => { "paths" => [ "app/**" ] } },
                                          "fields" => { "title" => { "required" => true },
                                                        "kind" => { "type" => "enum", "values" => %w[added fixed], "default" => "fixed" } } })

    relative = writer(input: "T\n\napp, api\n", interactive: true).call

    assert_equal({ "title" => "T", "kind" => "fixed", "surfaces" => %w[app api] }, saved(relative))
    assert_includes @output.string, "kind [added, fixed] (optional) [fixed]: "
    assert_includes @output.string, "surfaces (Which surfaces the change touches) [api, app] (comma separated): "
  end
end
