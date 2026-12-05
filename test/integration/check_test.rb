# frozen_string_literal: true

require "test_helper"

class CheckIntegrationTest < Minitest::Test
  TODAY = Date.new(2026, 12, 1)
  VERSION_FILE = "lib/demo/version.rb"
  VERSIONED = {
    "versioning" => { "files" => [ { "path" => VERSION_FILE, "pattern" => 'VERSION = "(?<version>[^"]+)"' } ] }
  }.freeze
  SURFACES = {
    "surfaces" => {
      "app" => { "paths" => [ "app/views/**" ], "exclude" => [ "app/views/admin/**" ] },
      "api" => { "paths" => [ "lib/api" ] }
    }
  }.freeze
  TOOLS = {
    "tools" => [
      { "name" => "search",
        "inputSchema" => { "type" => "object", "properties" => { "query" => { "type" => "string" } }, "required" => [ "query" ] } },
      { "name" => "fetch", "inputSchema" => { "type" => "object", "properties" => { "url" => { "type" => "string" } } } }
    ]
  }.freeze
  DATE_IDS = SURFACES.merge("versioning" => { "scheme" => "none", "release_id" => "date" }).freeze
  MCP = { "surfaces" => { "mcp" => { "contract" => { "file" => "mcp/tools.json", "differ" => "mcp_tools" } } } }.freeze

  # require_entry "always"

  def test_code_change_without_an_entry_fails
    root = project_with({}, "lib/demo.rb" => "1\n")
    on_feature(root, "lib/demo.rb" => "2\n")

    result = check(root)

    refute result.passed?
    assert_includes result.errors, "entry: this diff needs a changelog entry (any entry); add one with `shipnotes new`"
  end

  def test_code_change_with_an_added_entry_passes
    root = project_with({}, "lib/demo.rb" => "1\n")
    on_feature(root, "lib/demo.rb" => "2\n", entry_path("add-search") => entry_data("Add search", "added"))

    assert_passes check(root)
  end

  def test_change_only_to_ignored_files_needs_no_entry
    root = project_with({ "check" => { "ignore" => [ "docs/**", "*.md" ] } }, "lib/demo.rb" => "1\n")
    on_feature(root, "docs/guide/setup.md" => "Setup\n", "README.md" => "Read me\n")

    assert_passes check(root)
  end

  def test_ignored_files_do_not_excuse_a_code_change_beside_them
    root = project_with({ "check" => { "ignore" => [ "docs/**" ] } }, "lib/demo.rb" => "1\n")
    on_feature(root, "docs/guide.md" => "Guide\n", "lib/demo.rb" => "2\n")

    refute check(root).passed?
  end

  # Surfaces

  def test_change_under_a_surface_needs_an_entry_on_that_surface
    root = project_with(SURFACES)
    on_feature(root, "app/views/home/index.html.erb" => "<h1>Home</h1>\n")

    result = check(root)

    assert_includes result.errors, "entry: this diff needs a changelog entry (surfaces: app); add one with `shipnotes new`"
  end

  def test_entry_on_another_surface_does_not_cover_the_changed_one
    root = project_with(SURFACES)
    on_feature(root, "app/views/home/index.html.erb" => "<h1>Home</h1>\n",
                     entry_path("new-endpoint") => entry_data("New endpoint", "added", surfaces: [ "api" ]))

    result = check(root)

    assert_equal [ "entry: this diff changes the app surface; add an entry whose surfaces include app" ], result.errors
  end

  def test_entry_on_the_changed_surface_passes
    root = project_with(SURFACES)
    on_feature(root, "app/views/home/index.html.erb" => "<h1>Home</h1>\n",
                     entry_path("new-home") => entry_data("New home page", "added", surfaces: [ "app" ]))

    assert_passes check(root)
  end

  def test_excluded_paths_need_no_entry
    root = project_with(SURFACES)
    on_feature(root, "app/views/admin/users/index.html.erb" => "<h1>Users</h1>\n")

    assert_passes check(root)
  end

  def test_a_plain_directory_path_covers_files_nested_under_it
    root = project_with(SURFACES)
    on_feature(root, "lib/api/v1/users.rb" => "users\n")

    assert_includes check(root).errors, "entry: this diff needs a changelog entry (surfaces: api); add one with `shipnotes new`"
  end

  def test_a_plain_directory_path_does_not_cover_a_sibling_with_the_same_prefix
    root = project_with(SURFACES)
    on_feature(root, "lib/apiary.rb" => "bees\n", "lib/api.rb" => "api\n")

    assert_passes check(root)
  end

  def test_change_outside_every_surface_needs_no_entry
    root = project_with(SURFACES)
    on_feature(root, "lib/demo.rb" => "1\n")

    assert_passes check(root)
  end

  # Modified entries

  def test_modifying_an_older_unreleased_entry_does_not_satisfy_the_rule
    root = project_with({}, "lib/demo.rb" => "1\n", entry_path("add-search") => entry_data("Add search", "added"))
    on_feature(root, "lib/demo.rb" => "2\n", entry_path("add-search") => entry_data("Add search and filters", "added"))

    assert_includes check(root).errors, "entry: this diff needs a changelog entry (any entry); add one with `shipnotes new`"
  end

  def test_modifying_an_older_entry_on_the_surface_does_not_cover_it
    root = project_with(SURFACES, entry_path("new-home") => entry_data("New home page", "added", surfaces: [ "app" ]))
    on_feature(root, "app/views/home/index.html.erb" => "<h1>Home</h1>\n",
                     entry_path("new-home") => entry_data("A new home page", "added", surfaces: [ "app" ]))

    assert_includes check(root).errors, "entry: this diff needs a changelog entry (surfaces: app); add one with `shipnotes new`"
  end

  # Triggers

  def test_trigger_on_an_added_line_requires_an_entry
    root = project_with(trigger_config, "db/schema.rb" => "version 1\n")
    on_feature(root, "db/schema.rb" => "version 1\ncreate_table :users\n")

    result = check(root)

    assert_includes result.errors, "entry: this diff needs a changelog entry (any entry); add one with `shipnotes new`"
    assert_includes result.notes, "trigger: new table"
  end

  def test_trigger_on_a_removed_line_requires_an_entry
    root = project_with(trigger_config, "db/schema.rb" => "version 1\ncreate_table :users\n")
    on_feature(root, "db/schema.rb" => "version 1\n")

    assert_includes check(root).errors, "entry: this diff needs a changelog entry (any entry); add one with `shipnotes new`"
  end

  def test_trigger_is_satisfied_by_an_added_entry
    root = project_with(trigger_config, "db/schema.rb" => "version 1\n")
    on_feature(root, "db/schema.rb" => "version 1\ncreate_table :users\n",
                     entry_path("users-table") => entry_data("Store users", "added", surfaces: [ "api" ]))

    assert_passes check(root)
  end

  def test_trigger_ignores_lines_that_do_not_match
    root = project_with(trigger_config, "db/schema.rb" => "version 1\n")
    on_feature(root, "db/schema.rb" => "version 2\n")

    assert_passes check(root)
  end

  def test_trigger_ignores_matching_lines_outside_its_paths
    root = project_with(trigger_config, "lib/demo.rb" => "1\n")
    on_feature(root, "lib/demo.rb" => "create_table :users\n")

    assert_passes check(root)
  end

  def test_trigger_with_a_surface_requires_that_surface
    config = trigger_config("surface" => "api")
    root = project_with(config, "db/schema.rb" => "version 1\n")
    on_feature(root, "db/schema.rb" => "version 1\ncreate_table :users\n",
                     entry_path("home") => entry_data("New home page", "added", surfaces: [ "app" ]))

    assert_equal [ "entry: this diff changes the api surface; add an entry whose surfaces include api" ], check(root).errors
  end

  def test_a_diff_header_naming_a_matching_path_is_not_a_changed_line
    root = project_with(trigger_config, "db/schema.rb" => "version 1\n")
    on_feature(root, "db/create_table_notes.txt" => "notes\n")

    assert_passes check(root)
  end

  def test_a_deleted_file_header_is_not_a_changed_line
    root = project_with(trigger_config, "db/create_table_notes.txt" => "notes\n")
    git(root, "checkout", "-q", "-b", "feature")
    FileUtils.rm(File.join(root, "db/create_table_notes.txt"))
    commit(root, "feature")

    assert_passes check(root)
  end

  # entry_required: false

  def test_skipping_the_entry_rule_passes_and_notes_what_was_needed
    root = project_with({}, "lib/demo.rb" => "1\n")
    on_feature(root, "lib/demo.rb" => "2\n")

    result = check(root, entry_required: false)

    assert_passes result
    assert_includes result.notes, "entry rule skipped (this diff would need: any entry)"
  end

  def test_skipping_the_entry_rule_still_fails_on_schema_errors
    root = project_with({}, "lib/demo.rb" => "1\n")
    on_feature(root, "lib/demo.rb" => "2\n", entry_path("broken") => { "title" => "No kind" })

    result = check(root, entry_required: false)

    refute result.passed?
    assert_includes result.errors, "schema: changelog/unreleased/broken.yml: kind is required"
  end

  # Version files and release PRs

  def test_version_file_edited_by_hand_fails
    root = project_with(VERSIONED, VERSION_FILE => version_rb("1.0.0"))
    on_feature(root, VERSION_FILE => version_rb("1.1.0"), entry_path("add-search") => entry_data("Add search", "added"))

    result = check(root)

    refute result.passed?
    assert(result.errors.any? { |error| error.start_with?("versions: #{VERSION_FILE} changed") && error.include?("not a valid release") },
           result.errors.inspect)
  end

  def test_release_pr_with_version_ids_is_verified
    root = released_project(VERSIONED)
    feature_with_entry(root)

    release(root)

    assert_equal version_rb("1.1.0"), File.read(File.join(root, VERSION_FILE))
    result = check(root)
    assert_passes result
    assert_includes result.notes, "release PR verified"
  end

  def test_release_pr_with_date_ids_is_verified
    root = released_project(VERSIONED.merge("versioning" => VERSIONED["versioning"].merge("release_id" => "date")),
                            release_id: "2026.11.01.1")
    feature_with_entry(root)

    release(root)

    assert File.exist?(File.join(root, "changelog/releases/2026.12.01.1.yml"))
    result = check(root)
    assert_passes result
    assert_includes result.notes, "release PR verified"
  end

  def test_first_release_keeping_the_version_file_version_is_verified
    root = project_with(VERSIONED, VERSION_FILE => version_rb("1.0.0"))
    feature_with_entry(root)

    release(root, version: "1.0.0")

    assert File.exist?(File.join(root, "changelog/releases/1.0.0.yml"))
    result = check(root)
    assert_passes result
    assert_includes result.notes, "release PR verified"
  end

  def test_the_pr_that_adopts_shipnotes_may_backfill_releases
    root = git_project("lib/demo.rb" => "1\n")
    on_feature(root, Shipnotes::Config::FILE => YAML.dump(DATE_IDS), "CHANGELOG.md" => "# Changelog\n",
                     backfill_path("2026.11.01.1") => backfill("2026.11.01.1", "2026-11-01", "first"),
                     backfill_path("2026.11.08.1") => backfill("2026.11.08.1", "2026-11-08", "second"))

    result = check(root)

    assert_passes result
    assert(result.notes.any? { |note| note.start_with?("adopting Shipnotes") }, result.notes.inspect)
  end

  def test_a_backfilled_release_in_the_adopting_pr_must_still_be_valid
    root = git_project("lib/demo.rb" => "1\n")
    on_feature(root, Shipnotes::Config::FILE => YAML.dump(DATE_IDS),
                     backfill_path("2026.11.01.1") => backfill("2026.11.01.1", "2026-11-01", "first").except("date"))

    refute check(root).passed?
  end

  def test_a_hand_written_release_fails_once_the_changelog_folder_exists_without_a_config_file
    root = git_project(backfill_path("2026.11.01.1") => backfill("2026.11.01.1", "2026-11-01", "first"))
    on_feature(root, backfill_path("2026.11.08.1") => backfill("2026.11.08.1", "2026-11-08", "second"))

    assert_invalid_release check(root), "versions: the release entries must be exactly the unreleased files it deletes"
  end

  def test_release_file_edited_after_generation_fails
    root = released_project(VERSIONED)
    feature_with_entry(root)
    release(root)
    edit_release(root, "1.1.0") { |data| data["entries"].first["title"] = "Add search everywhere" }

    assert_invalid_release check(root), "versions: the release entries must be exactly the unreleased files it deletes"
  end

  def test_a_second_release_file_fails
    root = released_project(VERSIONED)
    feature_with_entry(root)
    release(root)
    data = YAML.load_file(File.join(root, "changelog/releases/1.1.0.yml"))
    write_yaml(root, "changelog/releases/1.1.1.yml", data.merge("release" => "1.1.1", "version" => "1.1.1"))
    commit(root, "second release")

    assert_invalid_release check(root), "versions: a release adds exactly one release file and changes no other"
  end

  def test_a_stray_file_in_a_release_pr_fails
    root = released_project(VERSIONED)
    feature_with_entry(root)
    release(root)
    write(root, "README.md", "Unrelated\n")
    commit(root, "stray")

    assert_invalid_release check(root), "versions: a release PR changes only the release, its entries, version files and the " \
                                        "changelog; also changed: README.md"
  end

  def test_version_files_that_do_not_match_the_release_fail
    root = released_project(VERSIONED)
    feature_with_entry(root)
    release(root)
    write(root, VERSION_FILE, version_rb("1.2.0"))
    commit(root, "wrong version")

    assert_invalid_release check(root), "versions: #{VERSION_FILE} is 1.2.0, expected 1.1.0"
  end

  def test_a_release_version_below_what_the_entries_require_fails
    config = VERSIONED.merge("versioning" => VERSIONED["versioning"].merge("release_id" => "date"))
    root = released_project(config, release_id: "2026.11.01.1")
    feature_with_entry(root)
    release(root)
    edit_release(root, "2026.12.01.1") { |data| data["version"] = "1.0.1" }
    write(root, VERSION_FILE, version_rb("1.0.1"))
    commit(root, "lower version")

    assert_invalid_release check(root), "versions: version 1.0.1 is below 1.1.0, which the entries require"
  end

  def test_a_release_pr_that_adds_an_unreleased_entry_fails
    root = released_project(VERSIONED)
    feature_with_entry(root)
    release(root)
    write_yaml(root, entry_path("sneaky"), entry_data("Sneaky change", "fixed"))
    commit(root, "extra entry")

    assert_invalid_release check(root), "versions: a release PR adds no unreleased entries"
  end

  # Contract surfaces

  def test_removed_tool_needs_an_entry_that_bumps_major
    root = project_with(MCP, "mcp/tools.json" => tools_json(TOOLS))
    on_feature(root, "mcp/tools.json" => tools_json(without_fetch),
                     entry_path("drop-fetch") => entry_data("Drop fetch", "changed", surfaces: [ "mcp" ]))

    result = check(root)

    assert_equal [ "breaking: mcp has 1 breaking change(s); add an entry with surfaces [mcp] that bumps the major version, " \
                   "or undo the change" ], result.errors
  end

  def test_removed_tool_with_a_major_kind_entry_passes
    root = project_with(MCP, "mcp/tools.json" => tools_json(TOOLS))
    on_feature(root, "mcp/tools.json" => tools_json(without_fetch),
                     entry_path("drop-fetch") => entry_data("Drop fetch", "removed", surfaces: [ "mcp" ]))

    assert_passes check(root)
  end

  def test_new_required_input_with_an_explicit_major_bump_passes
    root = project_with(MCP, "mcp/tools.json" => tools_json(TOOLS))
    on_feature(root, "mcp/tools.json" => tools_json(search_with_limit(required: true)),
                     entry_path("limit") => entry_data("Search takes a limit", "added", surfaces: [ "mcp" ], bump: "major"))

    assert_passes check(root)
  end

  def test_new_required_input_without_a_major_entry_fails
    root = project_with(MCP, "mcp/tools.json" => tools_json(TOOLS))
    on_feature(root, "mcp/tools.json" => tools_json(search_with_limit(required: true)),
                     entry_path("limit") => entry_data("Search takes a limit", "added", surfaces: [ "mcp" ]))

    assert(check(root).errors.any? { |error| error.start_with?("breaking: mcp has 1 breaking change(s)") })
  end

  def test_major_entry_on_another_surface_does_not_declare_the_break
    config = { "surfaces" => MCP["surfaces"].merge("api" => { "paths" => [ "lib/api/**" ] }) }
    root = project_with(config, "mcp/tools.json" => tools_json(TOOLS))
    on_feature(root, "mcp/tools.json" => tools_json(without_fetch),
                     entry_path("drop-v1") => entry_data("Drop API v1", "removed", surfaces: [ "api" ]),
                     entry_path("drop-fetch") => entry_data("Drop fetch", "fixed", surfaces: [ "mcp" ]))

    assert(check(root).errors.any? { |error| error.start_with?("breaking: mcp has 1 breaking change(s)") })
  end

  def test_new_optional_input_is_not_breaking
    root = project_with(MCP, "mcp/tools.json" => tools_json(TOOLS))
    on_feature(root, "mcp/tools.json" => tools_json(search_with_limit(required: false)),
                     entry_path("limit") => entry_data("Search takes a limit", "added", surfaces: [ "mcp" ]))

    result = check(root)

    assert_passes result
    assert(result.notes.any? { |note| note.start_with?("mcp:") && note.include?("input.limit") }, result.notes.inspect)
  end

  def test_contract_change_still_needs_an_entry_on_its_surface
    root = project_with(MCP, "mcp/tools.json" => tools_json(TOOLS))
    on_feature(root, "mcp/tools.json" => tools_json(search_with_limit(required: false)))

    assert_includes check(root).errors, "entry: this diff needs a changelog entry (surfaces: mcp); add one with `shipnotes new`"
  end

  # Uncommitted entries

  def test_uncommitted_entry_is_noted
    root = project_with({}, "lib/demo.rb" => "1\n")
    on_feature(root, "lib/demo.rb" => "2\n")
    write_yaml(root, entry_path("add-search"), entry_data("Add search", "added"))

    result = check(root)

    assert_includes result.notes, "changelog/unreleased/add-search.yml is not committed, so this check does not see it"
    refute result.passed?
  end

  def test_deleting_a_contract_file_is_a_breaking_change
    root = project_with(MCP, "mcp/tools.json" => tools_json(TOOLS))
    branch(root, "feature")
    File.delete(File.join(root, "mcp/tools.json"))
    write_yaml(root, entry_path("drop-mcp"), entry_data("Drop MCP", "changed", surfaces: [ "mcp" ]))
    commit(root, "feature")

    result = check(root)

    assert_includes result.notes, "mcp: #{Shipnotes::Finding.new(subject: 'mcp/tools.json', breaking: true, internal: false,
                                                                 message: 'contract file removed')}"
    assert(result.errors.any? { |error| error.start_with?("breaking: mcp has 1 breaking change(s)") })
  end

  private

    def project_with(config, files = {})
      git_project({ Shipnotes::Config::FILE => YAML.dump(config) }.merge(files))
    end

    def on_feature(root, files)
      branch(root, "feature")
      files.each { |path, content| content.is_a?(Hash) ? write_yaml(root, path, content) : write(root, path, content) }
      commit(root, "feature")
    end

    def check(root, entry_required: true)
      Shipnotes::Check.new(Shipnotes::Config.load(root), base: "main", entry_required: entry_required).call
    end

    def assert_passes(result)
      assert result.passed?, "expected the check to pass, got: #{result.errors.inspect}"
    end

    def assert_invalid_release(result, error)
      refute result.passed?
      assert_includes result.errors, error
      assert(result.errors.any? { |item| item.include?("is not a valid release") }, result.errors.inspect)
      refute_includes result.notes, "release PR verified"
    end

    def entry_path(slug) = "changelog/unreleased/#{slug}.yml"

    def entry_data(title, kind, **extra) = { "title" => title, "kind" => kind }.merge(extra.transform_keys(&:to_s))

    def version_rb(version) = "module Demo\n  VERSION = \"#{version}\"\nend\n"

    def trigger_config(extra = {})
      { "surfaces" => SURFACES["surfaces"],
        "triggers" => [ { "name" => "new table", "pattern" => "create_table", "paths" => [ "db/**" ] }.merge(extra) ] }
    end

    def released_project(config, release_id: "1.0.0")
      release = { "release" => release_id, "date" => "2026-11-01", "version" => "1.0.0",
                  "entries" => [ { "id" => "first", "title" => "First", "kind" => "added" } ] }
      project_with(config, VERSION_FILE => version_rb("1.0.0"), "changelog/releases/#{release_id}.yml" => release)
    end

    def feature_with_entry(root)
      on_feature(root, "lib/search.rb" => "search\n", entry_path("add-search") => entry_data("Add search", "added"))
    end

    # CI checks a release PR as a branch cut from main after the feature merged.
    def release(root, **options)
      git(root, "checkout", "-q", "main")
      git(root, "merge", "-q", "--no-ff", "feature", "-m", "Merge feature")
      branch(root, "release")
      Shipnotes::Releaser.new(Shipnotes::Config.load(root), today: TODAY).call(**options)
      commit(root, "release")
    end

    def edit_release(root, id)
      path = "changelog/releases/#{id}.yml"
      data = YAML.load_file(File.join(root, path))
      yield data
      write_yaml(root, path, data)
      commit(root, "edit release")
    end

    def backfill_path(id) = "changelog/releases/#{id}.yml"

    def backfill(id, date, entry_id)
      { "release" => id, "date" => date, "entries" => [ { "id" => entry_id, "title" => entry_id.capitalize, "kind" => "added", "surfaces" => [ "app" ] } ] }
    end

    def tools_json(catalog) = JSON.pretty_generate(catalog)

    def without_fetch = { "tools" => TOOLS["tools"].reject { |tool| tool["name"] == "fetch" } }

    def search_with_limit(required:)
      search = JSON.parse(JSON.generate(TOOLS["tools"].first))
      search["inputSchema"]["properties"]["limit"] = { "type" => "integer" }
      search["inputSchema"]["required"] << "limit" if required
      { "tools" => [ search, TOOLS["tools"].last ] }
    end
end
