# frozen_string_literal: true

require "test_helper"

class ConfigTest < Minitest::Test
  Config = Shipnotes::Config

  def build(data) = Config.new(root: project_dir, data: data)

  def assert_config_error(message, data)
    error = assert_raises(Config::Error) { build(data) }
    assert_equal message, error.message
  end

  def api_surface = { "api" => { "paths" => [ "app/api/**" ] } }

  def test_defaults_without_a_file
    config = Config.load(project_dir)

    assert_equal "changelog/unreleased", config.unreleased_dir
    assert_equal "changelog/releases", config.releases_dir
    assert_equal %w[title kind body bump], config.fields.keys
    assert config.field("title").required
    assert_equal %w[added changed deprecated removed fixed security], config.field(:kind).values
    assert_equal "always", config.check.require_entry
    assert config.versioning.semver?
    assert config.versioning.version_ids?
    assert_equal "major", config.versioning.levels["removed"]
    assert_equal "CHANGELOG.md", config.render.output
    assert_equal "kind", config.render.group_by
    refute config.surfaces?
  end

  def test_load_reads_the_file_and_strips_a_trailing_slash
    root = project_dir
    write_yaml(root, ".shipnotes.yml", { "directory" => "notes/" })

    assert_equal "notes/unreleased", Config.load(root).unreleased_dir
  end

  def test_load_reports_a_file_that_is_not_a_mapping_or_not_yaml
    root = project_dir
    write(root, ".shipnotes.yml", "- one\n- two\n")
    assert_equal ".shipnotes.yml must be a mapping", assert_raises(Config::Error) { Config.load(root) }.message

    write(root, ".shipnotes.yml", "fields: [unclosed\n")
    assert_match(/\A\.shipnotes\.yml is not valid YAML: /, assert_raises(Config::Error) { Config.load(root) }.message)
  end

  def test_rejects_unknown_top_level_keys
    assert_config_error "unknown keys in .shipnotes.yml: colour, size", { "colour" => 1, "size" => 2 }
  end

  def test_rejects_a_section_that_is_not_a_mapping
    assert_config_error "versioning must be a mapping", { "versioning" => "semver" }
    assert_config_error "directory must be a string", { "directory" => " " }
  end

  def test_surfaces_add_a_required_surfaces_field_and_switch_auto_check_to_surfaces
    config = build({ "surfaces" => { "public_api" => { "paths" => [ "api/**" ] } } })

    surfaces = config.field("surfaces")
    assert surfaces.required
    assert_equal [ "public_api" ], surfaces.values
    assert_equal "surfaces", config.check.require_entry
    assert_equal "Public api", config.surface("public_api").title
  end

  def test_field_errors
    assert_config_error "fields must be a mapping", { "fields" => {} }
    assert_config_error "field title must be a mapping", { "fields" => { "title" => "string" } }
    assert_config_error "field Title has a bad name; use lowercase letters, digits and _", { "fields" => { "Title" => {} } }
    assert_config_error "field title has unknown options: max", { "fields" => { "title" => { "max" => 3 } } }
    assert_config_error "field title type must be one of string, text, enum, list, date, boolean",
                        { "fields" => { "title" => { "type" => "number" } } }
    assert_config_error "field kind is an enum and needs values", { "fields" => { "kind" => { "type" => "enum" } } }
  end

  def test_reserved_field_names
    %w[id surfaces bump].each do |name|
      assert_config_error "field #{name} is reserved", { "fields" => { "title" => {}, name => {} } }
    end
  end

  def test_field_type_defaults_to_an_optional_string
    title = build({ "fields" => { "title" => {}, "kind" => { "type" => "enum", "values" => [ "fixed" ] } } }).field("title")

    assert_equal "string", title.type
    refute title.required
  end

  def test_fields_without_kind_drop_the_defaults_that_name_kind
    config = build({ "fields" => { "title" => { "required" => true } } })

    assert_equal %w[title bump], config.fields.keys
    assert_nil config.versioning.bump_field
    assert_nil config.render.group_by
  end

  def test_explicit_bump_field_or_group_by_naming_a_missing_field_still_fails
    fields = { "title" => { "required" => true } }

    assert_config_error "versioning.bump.field names unknown field kind",
                        { "fields" => fields, "versioning" => { "bump" => { "field" => "kind" } } }
    assert_config_error "render.group_by names unknown field kind", { "fields" => fields, "render" => { "group_by" => "kind" } }
  end

  def test_rule_errors
    assert_config_error "rules must be a list", { "rules" => {} }
    assert_config_error "rules[0] must be a mapping", { "rules" => [ "x" ] }
    assert_config_error "rules[0] has unknown keys: unless", { "rules" => [ { "unless" => {} } ] }
    assert_config_error "rules[0].when must be a mapping", { "rules" => [ { "when" => "kind" } ] }
    assert_config_error "rules[0].reject must be a mapping", { "rules" => [ { "reject" => [ "body" ] } ] }
    assert_config_error "rules[1] names unknown fields: severity, ticket",
                        { "rules" => [ { "require" => [ "body" ] },
                                       { "when" => { "severity" => "high" }, "require" => [ "ticket" ] } ] }
  end

  def test_surface_errors
    assert_config_error "surfaces must be a mapping", { "surfaces" => [ "api" ] }
    assert_config_error "surface API needs a lowercase slug key", { "surfaces" => { "API" => {} } }
    assert_config_error "surface key all is reserved", { "surfaces" => { "all" => { "paths" => [ "app/**" ] } } }
    assert_config_error "surface api must be a mapping", { "surfaces" => { "api" => [ "x" ] } }
    assert_config_error "surface api has unknown keys: owner", { "surfaces" => { "api" => { "owner" => "me" } } }
    assert_config_error "surface api contract needs file and differ",
                        { "surfaces" => { "api" => { "contract" => { "file" => "openapi.json" } } } }
  end

  def test_trigger_errors
    assert_config_error "triggers must be a list", { "triggers" => {} }
    assert_config_error "triggers[0] needs a pattern", { "triggers" => [ { "name" => "x" } ] }
    assert_config_error "triggers[0] names unknown surface web",
                        { "surfaces" => api_surface, "triggers" => [ { "pattern" => "x", "surface" => "web" } ] }
    error = assert_raises(Config::Error) { build({ "triggers" => [ { "pattern" => "(" } ] }) }
    assert_match(/\Atriggers\[0\]\.pattern is not a valid regular expression: /, error.message)
  end

  def test_trigger_defaults_its_name_and_compiles_its_pattern
    trigger = build({ "triggers" => [ { "pattern" => "def \\w+_api" } ] }).triggers.first

    assert_equal "trigger 1", trigger.name
    assert_match trigger.pattern, "def list_api"
  end

  def test_check_errors
    assert_config_error "check.require_entry must be auto, always or surfaces", { "check" => { "require_entry" => "never" } }
    assert_config_error "check.require_entry is surfaces, but no surfaces are configured",
                        { "check" => { "require_entry" => "surfaces" } }
  end

  def test_versioning_errors
    assert_config_error "versioning.scheme must be semver or none", { "versioning" => { "scheme" => "calver" } }
    assert_config_error "versioning.release_id must be version or date", { "versioning" => { "release_id" => "tag" } }
    assert_config_error "versioning.release_id must be date when scheme is none", { "versioning" => { "scheme" => "none" } }
    assert_config_error "versioning.initial must be a MAJOR.MINOR.PATCH version", { "versioning" => { "initial" => "1.0" } }
    assert_config_error "versioning.bump.levels must map values to major, minor, patch or none",
                        { "versioning" => { "bump" => { "field" => "kind", "levels" => { "added" => "huge" } } } }
    assert_config_error "versioning.bump.field names unknown field severity", { "versioning" => { "bump" => { "field" => "severity" } } }
    assert_config_error "versioning.bump.surfaces names unknown surfaces: web",
                        { "surfaces" => api_surface, "versioning" => { "bump" => { "field" => "kind", "surfaces" => %w[api web] } } }
  end

  def test_scheme_none_with_date_ids_is_valid
    versioning = build({ "versioning" => { "scheme" => "none", "release_id" => "date" } }).versioning

    refute versioning.semver?
    refute versioning.version_ids?
  end

  def test_version_file_errors
    files = ->(*specs) { { "versioning" => { "files" => specs } } }

    assert_config_error "versioning.files[0] needs a path", files.call({ "pattern" => "(.*)" })
    assert_config_error "versioning.files[0] needs exactly one of pattern or json", files.call({ "path" => "VERSION" })
    assert_config_error "versioning.files[1] needs exactly one of pattern or json",
                        files.call({ "path" => "a", "json" => "version" }, { "path" => "b", "json" => "version", "pattern" => "(.*)" })
    assert_config_error "versioning.files[0].pattern needs a (?<version>...) group", files.call({ "path" => "VERSION", "pattern" => "\\d+" })
    error = assert_raises(Config::Error) { build(files.call({ "path" => "VERSION", "pattern" => "[" })) }
    assert_match(/\Aversioning\.files\[0\]\.pattern is not a valid regular expression: /, error.message)
  end

  def test_version_files_accept_a_named_group_a_plain_group_or_a_json_path
    files = build({ "versioning" => { "files" => [
      { "path" => "lib/v.rb", "pattern" => 'VERSION = "(?<version>[^"]+)"' },
      { "path" => "VERSION", "pattern" => "(.+)" },
      { "path" => "package.json", "json" => "tool.version" }
    ] } }).versioning.files

    assert_equal [ "lib/v.rb", "VERSION", "package.json (tool.version)" ], files.map(&:label)
    assert_equal %w[tool version], files.last.json
  end

  def test_render_and_publication_must_name_known_fields
    assert_config_error "render.group_by names unknown field area", { "render" => { "group_by" => "area" } }
    assert_config_error "publication.audience_field names unknown field audience", { "publication" => { "audience_field" => "audience" } }
    assert_config_error "publication.flag_field names unknown field flag", { "publication" => { "flag_field" => "flag" } }
  end

  def test_render_details_keep_only_known_fields
    assert_equal [ "body" ], build({ "render" => { "details" => %w[body missing] } }).render.details
  end
end
