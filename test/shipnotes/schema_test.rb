# frozen_string_literal: true

require "test_helper"

class SchemaTest < Minitest::Test
  def schema(data = {}) = Shipnotes::Schema.new(Shipnotes::Config.new(root: project_dir, data: data))

  def release(**overrides)
    { "release" => "1.2.0", "date" => "2026-03-01", "version" => "1.2.0",
      "entries" => [ { "id" => "add-search", "title" => "Add search", "kind" => "added" } ] }.merge(overrides.transform_keys(&:to_s))
  end

  def test_valid_entry_has_no_errors
    assert_empty schema.entry_errors({ "title" => "Add search", "kind" => "added", "bump" => "none" })
  end

  def test_entry_must_be_a_mapping
    assert_equal [ "must be a mapping" ], schema.entry_errors([ "title" ])
    assert_equal [ "must be a mapping" ], schema.entry_errors(nil)
  end

  def test_entry_reports_unknown_missing_and_invalid_fields
    errors = schema.entry_errors({ "title" => "  ", "kind" => "improved", "owner" => "me", "bump" => "huge" })

    assert_includes errors, "unknown fields: owner"
    assert_includes errors, "title is required"
    assert_includes errors, "kind must be one of added, changed, deprecated, removed, fixed, security"
    assert_includes errors, "bump must be one of major, minor, patch, none"
    assert_equal 4, errors.size
  end

  def test_blank_optional_field_is_not_type_checked
    assert_empty schema.entry_errors({ "title" => "Add search", "kind" => "added", "body" => "" })
  end

  def test_rule_requires_a_field_when_its_condition_matches
    rules = schema({ "rules" => [ { "when" => { "kind" => %w[removed deprecated] }, "require" => [ "body" ] } ] })

    assert_equal [ "body is required when kind removed/deprecated" ], rules.entry_errors({ "title" => "Drop v1", "kind" => "removed" })
    assert_empty rules.entry_errors({ "title" => "Drop v1", "kind" => "removed", "body" => "Use v2." })
    assert_empty rules.entry_errors({ "title" => "Fix", "kind" => "fixed" })
  end

  def test_rule_rejects_a_value_when_its_condition_matches
    rules = schema({ "rules" => [ { "when" => { "kind" => "removed" }, "reject" => { "body" => [ "none" ] } } ] })

    assert_equal [ "body cannot be \"none\" when kind removed" ], rules.entry_errors({ "title" => "Drop", "kind" => "removed", "body" => " none " })
  end

  def test_rule_message_replaces_its_problems
    rules = schema({ "rules" => [ { "when" => { "kind" => "removed" }, "require" => [ "body" ], "reject" => { "title" => [ "x" ] },
                                    "message" => "a removal needs a migration path" } ] })

    assert_equal [ "a removal needs a migration path" ], rules.entry_errors({ "title" => "x", "kind" => "removed" })
    assert_empty rules.entry_errors({ "title" => "Drop", "kind" => "removed", "body" => "Use v2." })
  end

  def test_rule_condition_matches_any_value_of_a_list_field
    rules = schema({ "surfaces" => { "api" => { "paths" => [ "api/**" ] }, "app" => { "paths" => [ "app/**" ] } },
                     "rules" => [ { "when" => { "surfaces" => "api" }, "require" => [ "body" ] } ] })

    assert_equal [ "body is required when surfaces api" ], rules.entry_errors({ "title" => "T", "kind" => "added", "surfaces" => %w[app api] })
    assert_empty rules.entry_errors({ "title" => "T", "kind" => "added", "surfaces" => %w[app] })
  end

  def test_valid_release_has_no_errors
    assert_empty schema.release_errors(release, "1.2.0.yml")
    assert_empty schema.release_errors(release(release: "2026.03.01.2", version: nil), "2026.03.01.2.yml")
  end

  def test_release_must_be_a_mapping
    assert_equal [ "must be a mapping" ], schema.release_errors([], "1.2.0.yml")
  end

  def test_release_header_errors
    assert_equal [ "unknown fields: notes" ], schema.release_errors(release(notes: "x"), "1.2.0.yml")
    assert_equal [ "release 1.2.0 does not match its file name" ], schema.release_errors(release, "1.3.0.yml")
    assert_equal [ "date must be a YYYY-MM-DD date" ], schema.release_errors(release(date: "March"), "1.2.0.yml")
    assert_equal [ "version must be a MAJOR.MINOR.PATCH version", "version \"1.2\" does not match release 1.2.0" ],
                 schema.release_errors(release(version: "1.2"), "1.2.0.yml")
    assert_equal [ "version \"1.3.0\" does not match release 1.2.0" ], schema.release_errors(release(version: "1.3.0"), "1.2.0.yml")
    assert_equal [ "release must be a version or a YYYY.MM.DD.N id" ],
                 schema.release_errors(release(release: "spring", version: nil), "spring.yml")
  end

  def test_missing_release_id
    errors = schema.release_errors(release(release: nil, version: nil), "1.2.0.yml")

    assert_includes errors, "release id is missing"
  end

  def test_date_id_must_agree_with_its_date
    assert_equal [ "date 2026-03-02 does not match release 2026.03.01.1" ],
                 schema.release_errors(release(release: "2026.03.01.1", date: "2026-03-02", version: nil), "2026.03.01.1.yml")
  end

  def test_release_entries_errors
    assert_equal [ "entries must be a non-empty list" ], schema.release_errors(release(entries: []), "1.2.0.yml")
    entries = [ { "id" => "Bad Id", "title" => "x", "kind" => "added" }, { "id" => "ok", "title" => "x", "kind" => "nope" } ]

    assert_equal [ "entries[0] needs a slug id", "entries[1] (ok): kind must be one of added, changed, deprecated, removed, fixed, security" ],
                 schema.release_errors(release(entries: entries), "1.2.0.yml")
  end
end
