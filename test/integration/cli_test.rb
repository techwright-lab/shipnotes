# frozen_string_literal: true

require "test_helper"
require "rbconfig"

class CliIntegrationTest < Minitest::Test
  GEM_ROOT = File.expand_path("../..", __dir__)
  COMMANDS = %w[init new status lint check release render notes current next].freeze
  KINDS = "added|changed|deprecated|removed|fixed|security"

  # help and version

  def test_help_lists_every_command
    [ [], [ "help" ], [ "--help" ], [ "-h" ] ].each do |argv|
      status, out, err = run_cli(project_dir, *argv)

      assert_equal 0, status, argv.inspect
      assert out.start_with?("Usage: shipnotes COMMAND"), out
      COMMANDS.each { |command| assert_match(/^  #{command} +\S/, out, "#{command} missing from help") }
      assert_empty err
    end
  end

  def test_version_prints_the_gem_version
    [ "--version", "-v", "version" ].each do |flag|
      status, out, = run_cli(project_dir, flag)

      assert_equal 0, status
      assert_equal "#{Shipnotes::VERSION}\n", out
    end
  end

  def test_executable_loads_and_prints_the_version
    out, err, status = Open3.capture3(RbConfig.ruby, "exe/shipnotes", "--version", chdir: GEM_ROOT)

    assert status.success?, err
    assert_equal "#{Shipnotes::VERSION}\n", out
  end

  def test_unknown_command_exits_2
    status, out, err = run_cli(project_dir, "bogus")

    assert_equal 2, status
    assert_empty out
    assert_equal "shipnotes: unknown command \"bogus\"\nRun `shipnotes help` for usage.\n", err
  end

  def test_unknown_option_exits_2
    status, _out, err = run_cli(project_dir, "status", "--bogus")

    assert_equal 2, status
    assert_includes err, "--bogus"
  end

  def test_help_on_every_command_exits_0
    COMMANDS.each do |command|
      root = project_dir
      status, out, = run_cli(root, command, "--help")

      assert_equal 0, status, command
      assert out.start_with?("Usage: shipnotes #{command}"), out
      assert_includes out, "--root DIR"
      refute File.exist?(File.join(root, Shipnotes::Config::FILE)), "#{command} --help wrote files"
    end
  end

  # init

  def test_init_writes_the_config_and_folders
    root = project_dir

    status, out, = run_cli(root, "init")

    assert_equal 0, status
    assert_equal "created .shipnotes.yml\ncreated changelog/unreleased/\ncreated changelog/releases/\n", out
    assert File.file?(File.join(root, "changelog/unreleased/.keep"))
    assert File.file?(File.join(root, "changelog/releases/.keep"))
    config = Shipnotes::Config.load(root)
    refute config.surfaces?
    assert config.versioning.version_ids?
    assert_equal "CHANGELOG.md", config.render.output
  end

  def test_init_refuses_to_overwrite_a_config
    root = project_dir
    write(root, Shipnotes::Config::FILE, "directory: notes\n")

    status, _out, err = run_cli(root, "init")

    assert_equal 1, status
    assert_equal "shipnotes: .shipnotes.yml already exists\n", err
    assert_equal "directory: notes\n", File.read(File.join(root, Shipnotes::Config::FILE))
  end

  def test_init_rails_adds_an_app_surface_with_date_ids
    root = project_dir

    status, = run_cli(root, "init", "--rails")

    assert_equal 0, status
    app = Shipnotes::Config.load(root).surface("app")
    assert app.match?("app/views/home/index.html.erb")
    assert app.match?("config/routes.rb")
    refute app.match?("app/views/admin/users/index.html.erb")
    refute Shipnotes::Config.load(root).versioning.version_ids?
  end

  def test_init_version_file_is_bumped_by_release
    root = project_dir
    write(root, "lib/demo/version.rb", "module Demo\n  VERSION = \"0.4.0\"\nend\n")

    assert_equal 0, run_cli(root, "init", "--version-file", "lib/demo/version.rb").first
    assert_equal 0, run_cli(root, "new", "--title", "Add search", "--kind", "added").first
    status, out, err = run_cli(root, "release")

    assert_equal 0, status, err
    assert_includes out, "(0.4.0 -> 0.5.0)"
    assert_equal "module Demo\n  VERSION = \"0.5.0\"\nend\n", File.read(File.join(root, "lib/demo/version.rb"))
  end

  def test_init_rails_with_a_version_file_names_releases_by_version
    root = project_dir

    run_cli(root, "init", "--rails", "--version-file", "lib/demo/version.rb")

    config = Shipnotes::Config.load(root)
    assert config.versioning.version_ids?
    assert_equal [ "lib/demo/version.rb" ], config.versioning.files.map(&:path)
    assert config.surface("app")
  end

  # new

  def test_new_writes_an_entry_from_flags
    root = project_dir

    status, out, = run_cli(root, "new", "--title", "Add search", "--kind", "added", "--body", "Find anything.")

    assert_equal 0, status
    assert_equal "created changelog/unreleased/add-search.yml\n", out
    assert_equal({ "title" => "Add search", "kind" => "added", "body" => "Find anything." }, read_entry(root, "add-search"))
  end

  def test_new_accepts_field_pairs_and_dashed_field_flags
    root = project_dir
    write_yaml(root, Shipnotes::Config::FILE, "fields" => {
      "title" => { "type" => "string", "required" => true },
      "kind" => { "type" => "enum", "values" => %w[added fixed] },
      "ticket_url" => { "type" => "string" },
      "audience" => { "type" => "enum", "values" => %w[public internal] }
    })

    status, _out, err = run_cli(root, "new", "--title", "Add search", "--ticket-url", "https://example.test/1",
                                "--field", "audience=internal")

    assert_equal 0, status, err
    assert_equal({ "title" => "Add search", "ticket_url" => "https://example.test/1", "audience" => "internal" },
                 read_entry(root, "add-search"))
  end

  def test_new_field_pair_without_a_value_is_a_usage_error
    status, = run_cli(project_dir, "new", "--title", "Add search", "--field", "kind")

    assert_equal 2, status
  end

  def test_new_rejects_an_unknown_field
    root = project_dir

    status, _out, err = run_cli(root, "new", "--title", "Add search", "--kind", "added", "--field", "color=blue")

    assert_equal 1, status
    assert_includes err, "unknown fields: color"
    assert_empty Dir.glob(File.join(root, "changelog/unreleased/*.yml"))
  end

  def test_new_uses_the_given_slug
    root = project_dir

    status, out, = run_cli(root, "new", "--title", "Add search", "--kind", "added", "--slug", "search-v2")

    assert_equal 0, status
    assert_equal "created changelog/unreleased/search-v2.yml\n", out
  end

  def test_new_rejects_a_bad_slug
    status, _out, err = run_cli(project_dir, "new", "--title", "Add search", "--kind", "added", "--slug", "Search V2")

    assert_equal 1, status
    assert_includes err, "slug \"Search V2\" must be lowercase letters, digits and -"
  end

  def test_new_picks_a_free_slug_for_a_repeated_title
    root = project_dir
    run_cli(root, "new", "--title", "Add search", "--kind", "added")

    _status, out, = run_cli(root, "new", "--title", "Add search", "--kind", "fixed")

    assert_equal "created changelog/unreleased/add-search-2.yml\n", out
    assert_equal "added", read_entry(root, "add-search")["kind"]
  end

  def test_new_without_a_terminal_names_the_missing_flags
    root = project_dir

    status, out, err = run_cli(root, "new", "--title", "Add search", input: "added\n")

    assert_equal 1, status
    assert_equal "shipnotes: missing required fields: kind\n  pass --kind #{KINDS}\n", err
    assert_empty out
    assert_empty Dir.glob(File.join(root, "changelog/unreleased/*.yml"))
  end

  def test_new_rejects_a_value_outside_the_enum
    status, _out, err = run_cli(project_dir, "new", "--title", "Add search", "--kind", "great")

    assert_equal 1, status
    assert_includes err, "kind must be one of added, changed, deprecated, removed, fixed, security"
  end

  def test_new_splits_list_fields
    root = project_dir
    write_yaml(root, Shipnotes::Config::FILE, "surfaces" => { "api" => { "paths" => [ "lib/api" ] }, "app" => { "paths" => [ "app" ] } })

    status, _out, err = run_cli(root, "new", "--title", "Add search", "--kind", "added", "--surfaces", "api, app")

    assert_equal 0, status, err
    assert_equal [ "api", "app" ], read_entry(root, "add-search")["surfaces"]
  end

  # status

  def test_status_without_entries
    status, out, = run_cli(project_dir, "status")

    assert_equal 0, status
    assert_equal "current version: 0.0.0\nno unreleased entries\n", out
  end

  def test_status_lists_entries_with_their_bump_and_the_next_version
    root = project_dir
    add_release(root, "1.4.0")
    add_entry(root, "add-search", "title" => "Add search", "kind" => "added")
    add_entry(root, "fix-login", "title" => "Fix login", "kind" => "fixed")

    status, out, = run_cli(root, "status")

    assert_equal 0, status
    assert_equal <<~TEXT, out
      current version: 1.4.0
      unreleased entries (2):
        add-search [minor]: Add search
        fix-login [patch]: Fix login
      next version: 1.5.0
    TEXT
  end

  def test_status_counts_problems
    root = project_dir
    add_entry(root, "broken", "title" => "No kind")

    _status, out, = run_cli(root, "status")

    assert_includes out, "1 problem(s); run `shipnotes lint`"
  end

  def test_status_finds_the_config_from_a_subdirectory
    root = project_dir
    write_yaml(root, Shipnotes::Config::FILE, "directory" => "notes")
    write_yaml(root, "notes/unreleased/add-search.yml", "title" => "Add search", "kind" => "added")
    FileUtils.mkdir_p(File.join(root, "lib/deep"))

    _status, out, = run_cli(File.join(root, "lib/deep"), "status")

    assert_includes out, "add-search [minor]: Add search"
  end

  # lint

  def test_lint_passes_valid_entries
    root = project_dir
    add_entry(root, "add-search", "title" => "Add search", "kind" => "added")

    status, out, err = run_cli(root, "lint")

    assert_equal 0, status
    assert_equal "✓ changelog entries are valid\n", out
    assert_empty err
  end

  def test_lint_reports_each_problem
    root = project_dir
    add_entry(root, "broken", "title" => "No kind")
    write(root, "changelog/unreleased/notes.txt", "stray")

    status, _out, err = run_cli(root, "lint")

    assert_equal 1, status
    assert_includes err, "✗ changelog/unreleased/broken.yml: kind is required\n"
    assert_includes err, "✗ changelog/unreleased/notes.txt: only .yml files belong in changelog/\n"
  end

  # check

  def test_check_fails_a_change_without_an_entry
    root = git_project("lib/demo.rb" => "1\n")
    on_feature(root, "lib/demo.rb" => "2\n")

    status, _out, err = run_cli(root, "check", "main")

    assert_equal 1, status
    assert_equal "✗ entry: this diff needs a changelog entry (any entry); add one with `shipnotes new`\n", err
  end

  def test_check_passes_a_change_with_an_entry
    root = git_project("lib/demo.rb" => "1\n")
    on_feature(root, "lib/demo.rb" => "2\n", "changelog/unreleased/add-search.yml" => { "title" => "Add search", "kind" => "added" })

    status, out, err = run_cli(root, "check", "main")

    assert_equal 0, status, err
    assert_includes out, "✓ shipnotes check passed against main\n"
  end

  def test_check_skip_entry_passes_and_prints_the_note
    root = git_project("lib/demo.rb" => "1\n")
    on_feature(root, "lib/demo.rb" => "2\n")

    status, out, = run_cli(root, "check", "main", "--skip-entry")

    assert_equal 0, status
    assert_includes out, "  entry rule skipped (this diff would need: any entry)\n"
  end

  def test_check_needs_a_base_ref
    status, _out, err = run_cli(git_project, "check")

    assert_equal 2, status
    assert_includes err, "BASE_REF"
  end

  def test_check_with_an_unknown_base_fails_cleanly
    status, _out, err = run_cli(git_project, "check", "nope")

    assert_equal 1, status
    assert err.start_with?("shipnotes: git merge-base nope HEAD failed"), err
  end

  # release

  def test_release_dry_run_prints_the_plan_and_writes_nothing
    root = project_dir
    add_entry(root, "add-search", "title" => "Add search", "kind" => "added")

    status, out, = run_cli(root, "release", "--dry-run")

    assert_equal 0, status
    assert_equal <<~TEXT, out
      would release 0.1.0 (0.0.0 -> 0.1.0) with add-search
        would write changelog/releases/0.1.0.yml
        would write CHANGELOG.md
        would delete changelog/unreleased/add-search.yml
    TEXT
    assert File.exist?(File.join(root, "changelog/unreleased/add-search.yml"))
    refute File.exist?(File.join(root, "changelog/releases/0.1.0.yml"))
    refute File.exist?(File.join(root, "CHANGELOG.md"))
  end

  def test_release_writes_the_release
    root = project_dir
    add_entry(root, "add-search", "title" => "Add search", "kind" => "added")

    status, out, = run_cli(root, "release", "--date", "2026-11-15")

    assert_equal 0, status
    assert_equal <<~TEXT, out
      released 0.1.0 (0.0.0 -> 0.1.0) with add-search
        wrote changelog/releases/0.1.0.yml
        wrote CHANGELOG.md
        deleted changelog/unreleased/add-search.yml
    TEXT
    assert_equal "2026-11-15", YAML.load_file(File.join(root, "changelog/releases/0.1.0.yml"))["date"]
    assert_includes File.read(File.join(root, "CHANGELOG.md")), "## [0.1.0] - 2026-11-15"
    refute File.exist?(File.join(root, "changelog/unreleased/add-search.yml"))
  end

  def test_release_with_a_chosen_version
    root = project_dir
    add_entry(root, "add-search", "title" => "Add search", "kind" => "added")

    status, out, = run_cli(root, "release", "--version", "1.0.0")

    assert_equal 0, status
    assert out.start_with?("released 1.0.0 (0.0.0 -> 1.0.0) with add-search\n"), out
    assert_equal "1.0.0", YAML.load_file(File.join(root, "changelog/releases/1.0.0.yml"))["version"]
  end

  def test_release_rejects_a_version_below_the_computed_one
    root = project_dir
    add_release(root, "1.0.0")
    add_entry(root, "add-search", "title" => "Add search", "kind" => "added")

    status, _out, err = run_cli(root, "release", "--version", "1.0.1")

    assert_equal 1, status
    assert_equal "shipnotes: version 1.0.1 is below 1.1.0, which the entries require\n", err
    assert File.exist?(File.join(root, "changelog/unreleased/add-search.yml"))
  end

  def test_release_rejects_a_malformed_date
    root = project_dir
    add_entry(root, "add-search", "title" => "Add search", "kind" => "added")

    status, _out, err = run_cli(root, "release", "--date", "15.11.2026")

    assert_equal 1, status
    assert_equal "shipnotes: --date must be YYYY-MM-DD\n", err
  end

  def test_release_without_entries
    status, out, = run_cli(project_dir, "release")

    assert_equal 0, status
    assert_equal "no unreleased entries; nothing to release\n", out
  end

  def test_release_with_invalid_entries_fails
    root = project_dir
    add_entry(root, "broken", "title" => "No kind")

    status, _out, err = run_cli(root, "release")

    assert_equal 1, status
    assert err.start_with?("shipnotes: fix the changelog first:\n"), err
    assert_includes err, "changelog/unreleased/broken.yml: kind is required"
  end

  # render

  def test_render_to_stdout
    root = released_project

    status, out, = run_cli(root, "render", "--output", "-")

    assert_equal 0, status
    assert out.start_with?("# Changelog\n"), out
    assert_includes out, "## [1.1.0] - 2026-11-20"
    assert_includes out, "## [1.0.0] - 2026-11-01"
    assert_operator out.index("[1.1.0]"), :<, out.index("[1.0.0]")
    refute File.exist?(File.join(root, "CHANGELOG.md"))
  end

  def test_render_writes_the_configured_output
    root = released_project

    status, out, = run_cli(root, "render")

    assert_equal 0, status
    assert_equal "wrote CHANGELOG.md\n", out
    assert_includes File.read(File.join(root, "CHANGELOG.md")), "### Added\n\n- Add search\n"
  end

  def test_render_writes_to_a_chosen_path
    root = released_project

    status, out, = run_cli(root, "render", "--output", "CHANGES.md")

    assert_equal 0, status
    assert_equal "wrote CHANGES.md\n", out
    assert_includes File.read(File.join(root, "CHANGES.md")), "## [1.1.0] - 2026-11-20"
  end

  def test_render_creates_the_folder_of_a_chosen_path
    root = released_project

    status, out, = run_cli(root, "render", "--output", "docs/CHANGES.md")

    assert_equal 0, status
    assert_equal "wrote docs/CHANGES.md\n", out
    assert_includes File.read(File.join(root, "docs/CHANGES.md")), "## [1.1.0] - 2026-11-20"
  end

  def test_render_unreleased_adds_the_pending_entries
    root = released_project
    add_entry(root, "fix-login", "title" => "Fix login", "kind" => "fixed")

    _status, with_pending, = run_cli(root, "render", "--output", "-", "--unreleased")
    _status, without, = run_cli(root, "render", "--output", "-")

    assert_includes with_pending, "## [Unreleased]\n\n### Fixed\n\n- Fix login\n"
    assert_operator with_pending.index("[Unreleased]"), :<, with_pending.index("[1.1.0]")
    refute_includes without, "Unreleased"
    refute_includes without, "Fix login"
  end

  # notes

  def test_notes_for_a_release_id
    status, out, = run_cli(released_project, "notes", "1.0.0")

    assert_equal 0, status
    assert_equal "## Fixed\n\n- Fix crash", out.strip
  end

  def test_notes_for_a_v_prefixed_version
    root = released_project("versioning" => { "release_id" => "date" })

    status, out, = run_cli(root, "notes", "v1.1.0")

    assert_equal 0, status
    assert_equal "## Added\n\n- Add search", out.strip
  end

  def test_notes_without_an_argument_prints_the_latest_release
    _status, out, = run_cli(released_project, "notes")

    assert_equal "## Added\n\n- Add search", out.strip
  end

  def test_notes_for_an_unknown_release
    status, _out, err = run_cli(released_project, "notes", "v9.9.9")

    assert_equal 1, status
    assert_equal "shipnotes: no release v9.9.9\n", err
  end

  def test_notes_without_releases
    status, _out, err = run_cli(project_dir, "notes")

    assert_equal 1, status
    assert_equal "shipnotes: no releases yet\n", err
  end

  # current and next

  def test_current_defaults_to_the_initial_version
    status, out, = run_cli(project_dir, "current")

    assert_equal 0, status
    assert_equal "0.0.0\n", out
  end

  def test_current_follows_the_release_history
    _status, out, = run_cli(released_project, "current")

    assert_equal "1.1.0\n", out
  end

  def test_current_reads_the_version_file_before_the_first_release
    root = project_dir
    write_yaml(root, Shipnotes::Config::FILE, "versioning" => {
      "files" => [ { "path" => "package.json", "json" => "version" } ]
    })
    write(root, "package.json", JSON.generate("name" => "demo", "version" => "3.2.1"))

    _status, out, = run_cli(root, "current")

    assert_equal "3.2.1\n", out
  end

  def test_next_follows_the_unreleased_entries
    root = released_project
    add_entry(root, "drop-v1", "title" => "Drop v1", "kind" => "removed")

    status, out, = run_cli(root, "next")

    assert_equal 0, status
    assert_equal "2.0.0\n", out
  end

  def test_next_without_entries_is_the_current_version
    _status, out, = run_cli(released_project, "next")

    assert_equal "1.1.0\n", out
  end

  def test_current_and_next_need_a_versioned_project
    root = project_dir
    write_yaml(root, Shipnotes::Config::FILE, "versioning" => { "scheme" => "none", "release_id" => "date" })

    [ "current", "next" ].each do |command|
      status, out, err = run_cli(root, command)

      assert_equal 1, status, command
      assert_empty out
      assert_equal "shipnotes: this project does not version releases\n", err
    end
  end

  def test_new_reads_the_root_given_with_an_equals_sign
    root = project_dir
    elsewhere = project_dir

    status, out, = run_cli(elsewhere, "new", "--root=#{root}", "--title", "Add search", "--kind", "added")

    assert_equal 0, status
    assert_equal "created changelog/unreleased/add-search.yml\n", out
    assert File.exist?(File.join(root, "changelog/unreleased/add-search.yml"))
    refute Dir.exist?(File.join(elsewhere, "changelog"))
  end

  private

    def on_feature(root, files)
      branch(root, "feature")
      files.each { |path, content| content.is_a?(Hash) ? write_yaml(root, path, content) : write(root, path, content) }
      commit(root, "feature")
    end

    def add_entry(root, slug, data) = write_yaml(root, "changelog/unreleased/#{slug}.yml", data)

    def read_entry(root, slug) = YAML.load_file(File.join(root, "changelog/unreleased/#{slug}.yml"))

    def add_release(root, version, id: version, date: "2026-11-01", entries: [ { "id" => "fix-crash", "title" => "Fix crash", "kind" => "fixed" } ])
      write_yaml(root, "changelog/releases/#{id}.yml", "release" => id, "date" => date, "version" => version, "entries" => entries)
    end

    def released_project(config = {})
      root = project_dir
      write_yaml(root, Shipnotes::Config::FILE, config) unless config.empty?
      date_ids = config.dig("versioning", "release_id") == "date"
      add_release(root, "1.0.0", id: date_ids ? "2026.11.01.1" : "1.0.0")
      add_release(root, "1.1.0", id: date_ids ? "2026.11.20.1" : "1.1.0", date: "2026-11-20",
                                 entries: [ { "id" => "add-search", "title" => "Add search", "kind" => "added" } ])
      root
    end
end
