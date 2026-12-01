# frozen_string_literal: true

require "test_helper"

class ReleaserIntegrationTest < Minitest::Test
  TODAY = Date.new(2026, 12, 1)
  VERSION_FILE = "lib/demo/version.rb"
  VERSIONED = {
    "versioning" => { "files" => [ { "path" => VERSION_FILE, "pattern" => 'VERSION = "(?<version>[^"]+)"' } ] }
  }.freeze

  def test_no_entries_returns_nil_and_writes_nothing
    root = project({})

    assert_nil release(root)
    refute File.exist?(File.join(root, "CHANGELOG.md"))
  end

  def test_invalid_entries_abort_the_release
    root = project({})
    add_entry(root, "broken", "title" => "No kind")

    error = assert_raises(Shipnotes::Releaser::Error) { release(root) }

    assert_match(/\Afix the changelog first:\n/, error.message)
    assert_includes error.message, "changelog/unreleased/broken.yml: kind is required"
    assert File.exist?(File.join(root, "changelog/unreleased/broken.yml"))
  end

  def test_version_file_out_of_sync_with_the_release_history_aborts
    root = project(VERSIONED, VERSION_FILE => version_rb("1.1.0"))
    add_release(root, "1.2.0")
    add_entry(root, "add-search", "title" => "Add search", "kind" => "added")

    error = assert_raises(Shipnotes::Releaser::Error) { release(root) }

    assert_equal "#{VERSION_FILE} is \"1.1.0\", but the release history is at 1.2.0", error.message
    assert_empty Dir.glob(File.join(root, "changelog/releases/1.3.0.yml"))
  end

  def test_missing_version_file_aborts
    root = project(VERSIONED)
    add_entry(root, "add-search", "title" => "Add search", "kind" => "added")

    error = assert_raises(Shipnotes::Releaser::Error) { release(root) }

    assert_equal "version files not found: #{VERSION_FILE}", error.message
  end

  def test_bump_follows_the_highest_entry_level
    { [ "fixed" ] => "1.2.4", [ "fixed", "added" ] => "1.3.0", [ "added", "removed", "fixed" ] => "2.0.0",
      [ "security" ] => "1.2.4", [ "deprecated" ] => "1.3.0" }.each do |kinds, expected|
      root = project(VERSIONED, VERSION_FILE => version_rb("1.2.3"))
      add_release(root, "1.2.3")
      kinds.each_with_index { |kind, index| add_entry(root, "change-#{index}", "title" => "Change #{index}", "kind" => kind) }

      result = release(root)

      assert_equal expected, result.version, kinds.inspect
      assert_equal "1.2.3", result.previous_version
      assert_equal version_rb(expected), File.read(File.join(root, VERSION_FILE)), kinds.inspect
    end
  end

  def test_explicit_bump_overrides_the_kind
    root = project({})
    add_release(root, "1.2.3")
    add_entry(root, "drop-v1", "title" => "Drop v1", "kind" => "fixed", "bump" => "major")

    assert_equal "2.0.0", release(root).version
  end

  def test_version_named_releases_bump_at_least_a_patch
    root = project({})
    add_release(root, "1.2.3")
    add_entry(root, "typo", "title" => "Typo", "kind" => "fixed", "bump" => "none")

    assert_equal "1.2.4", release(root).version
  end

  def test_release_writes_the_release_file
    root = project({})
    add_release(root, "1.2.3")
    add_entry(root, "add-search", "title" => "Add search", "kind" => "added", "body" => "Find anything.")

    result = release(root)

    assert_equal "1.3.0", result.id
    assert_equal({ "release" => "1.3.0", "date" => "2026-12-01", "version" => "1.3.0",
                   "entries" => [ { "id" => "add-search", "title" => "Add search", "kind" => "added", "body" => "Find anything." } ] },
                 YAML.load_file(File.join(root, "changelog/releases/1.3.0.yml")))
  end

  def test_release_deletes_the_released_entries
    root = project({})
    add_entry(root, "add-search", "title" => "Add search", "kind" => "added")
    add_entry(root, "fix-login", "title" => "Fix login", "kind" => "fixed")

    result = release(root)

    assert_equal [ "changelog/unreleased/add-search.yml", "changelog/unreleased/fix-login.yml" ], result.deleted.sort
    assert_empty Dir.glob(File.join(root, "changelog/unreleased/*.yml"))
  end

  def test_release_renders_the_changelog
    root = project({})
    add_release(root, "0.1.0")
    add_entry(root, "add-search", "title" => "Add search", "kind" => "added")
    add_entry(root, "fix-login", "title" => "Fix login", "kind" => "fixed")

    release(root)

    changelog = File.read(File.join(root, "CHANGELOG.md"))
    assert changelog.start_with?("# Changelog\n"), changelog
    assert_includes changelog, "## [0.2.0] - 2026-12-01"
    assert_includes changelog, "### Added\n\n- Add search\n"
    assert_includes changelog, "### Fixed\n\n- Fix login\n"
    assert_operator changelog.index("## [0.2.0]"), :<, changelog.index("## [0.1.0]")
  end

  def test_dry_run_reports_without_writing
    root = project(VERSIONED, VERSION_FILE => version_rb("1.0.0"))
    add_entry(root, "add-search", "title" => "Add search", "kind" => "added")
    before = snapshot(root)

    result = release(root, dry_run: true)

    assert_equal "1.1.0", result.version
    assert result.dry_run
    assert_equal [ "changelog/releases/1.1.0.yml", VERSION_FILE, "CHANGELOG.md" ], result.written
    assert_equal before, snapshot(root)
  end

  def test_version_override_must_be_greater_than_the_current_version
    root = project({})
    add_release(root, "1.2.0")
    add_entry(root, "typo", "title" => "Typo", "kind" => "fixed")

    error = assert_raises(Shipnotes::Releaser::Error) { release(root, version: "1.2.0") }

    assert_includes error.message, "version 1.2.0 must be greater than 1.2.0"
  end

  def test_version_override_may_not_go_below_what_the_entries_require
    root = project({})
    add_release(root, "1.2.0")
    add_entry(root, "add-search", "title" => "Add search", "kind" => "added")

    error = assert_raises(Shipnotes::Releaser::Error) { release(root, version: "1.2.1") }

    assert_equal "version 1.2.1 is below 1.3.0, which the entries require", error.message
  end

  def test_version_override_above_the_computed_version_is_used
    root = project({})
    add_release(root, "1.2.0")
    add_entry(root, "typo", "title" => "Typo", "kind" => "fixed")

    assert_equal "2.0.0", release(root, version: "2.0.0").version
  end

  def test_first_release_may_keep_the_starting_version
    root = project(VERSIONED, VERSION_FILE => version_rb("1.0.0"))
    add_entry(root, "add-search", "title" => "Add search", "kind" => "added")

    result = release(root, version: "1.0.0")

    assert_equal "1.0.0", result.version
    assert File.exist?(File.join(root, "changelog/releases/1.0.0.yml"))
    assert_equal version_rb("1.0.0"), File.read(File.join(root, VERSION_FILE))
  end

  def test_later_release_may_not_keep_the_starting_version
    root = project(VERSIONED, VERSION_FILE => version_rb("1.0.0"))
    add_release(root, "1.0.0")
    add_entry(root, "add-search", "title" => "Add search", "kind" => "added")

    error = assert_raises(Shipnotes::Releaser::Error) { release(root, version: "1.0.0") }

    assert_includes error.message, "version 1.0.0 must be greater than 1.0.0"
  end

  def test_pre_release_version_is_accepted
    root = project(VERSIONED, VERSION_FILE => version_rb("1.2.0"))
    add_release(root, "1.2.0")
    add_entry(root, "drop-v1", "title" => "Drop v1", "kind" => "removed")

    result = release(root, version: "2.0.0-rc.1")

    assert_equal "2.0.0-rc.1", result.version
    assert_equal version_rb("2.0.0-rc.1"), File.read(File.join(root, VERSION_FILE))
    assert File.exist?(File.join(root, "changelog/releases/2.0.0-rc.1.yml"))
  end

  def test_release_after_a_pre_release_lands_on_its_core_version
    root = project({})
    add_release(root, "2.0.0-rc.1")
    add_entry(root, "fix-login", "title" => "Fix login", "kind" => "fixed")

    assert_equal "2.0.0", release(root).version
  end

  def test_invalid_version_override_is_rejected
    root = project({})
    add_entry(root, "typo", "title" => "Typo", "kind" => "fixed")

    error = assert_raises(Shipnotes::Releaser::Error) { release(root, version: "1.2") }

    assert_equal "\"1.2\" is not a MAJOR.MINOR.PATCH version", error.message
    assert_empty Dir.glob(File.join(root, "changelog/releases/*.yml"))
  end

  def test_date_ids_increment_within_a_day
    root = project("versioning" => { "release_id" => "date" })
    add_entry(root, "add-search", "title" => "Add search", "kind" => "added")
    first = release(root)
    add_entry(root, "fix-login", "title" => "Fix login", "kind" => "fixed")
    second = release(root)

    assert_equal "2026.12.01.1", first.id
    assert_equal "2026.12.01.2", second.id
    assert_equal [ "0.1.0", "0.1.1" ], [ first.version, second.version ]
    assert File.exist?(File.join(root, "changelog/releases/2026.12.01.2.yml"))
  end

  def test_date_id_follows_the_release_date
    root = project("versioning" => { "release_id" => "date" })
    add_entry(root, "add-search", "title" => "Add search", "kind" => "added")

    result = release(root, date: "2026-11-15")

    assert_equal "2026.11.15.1", result.id
    assert_equal "2026-11-15", result.date
  end

  def test_malformed_date_is_rejected
    root = project({})
    add_entry(root, "add-search", "title" => "Add search", "kind" => "added")

    error = assert_raises(Shipnotes::Releaser::Error) { release(root, date: "01/12/2026") }

    assert_equal "--date must be YYYY-MM-DD", error.message
  end

  def test_unversioned_project_releases_without_a_version
    root = project("versioning" => { "scheme" => "none", "release_id" => "date" })
    add_entry(root, "add-search", "title" => "Add search", "kind" => "added")

    result = release(root)

    assert_nil result.version
    assert_equal "2026.12.01.1", result.id
    data = YAML.load_file(File.join(root, "changelog/releases/2026.12.01.1.yml"))
    refute data.key?("version")
    assert_equal [ "add-search" ], data["entries"].map { |item| item["id"] }
  end

  def test_unversioned_project_rejects_a_version
    root = project("versioning" => { "scheme" => "none", "release_id" => "date" })
    add_entry(root, "add-search", "title" => "Add search", "kind" => "added")

    error = assert_raises(Shipnotes::Releaser::Error) { release(root, version: "1.0.0") }

    assert_equal "this project does not version releases (versioning.scheme: none)", error.message
  end

  # A backport published after 1.1.0 makes 1.0.1 the latest release, so the
  # computed minor bump lands on the existing 1.1.0.
  def test_existing_release_file_is_not_overwritten
    root = project({})
    add_release(root, "1.1.0", date: "2026-10-01", entry_id: "newer")
    add_release(root, "1.0.1", date: "2026-11-01", entry_id: "backport")
    add_entry(root, "add-search", "title" => "Add search", "kind" => "added")
    before = File.read(File.join(root, "changelog/releases/1.1.0.yml"))

    error = assert_raises(Shipnotes::Releaser::Error) { release(root) }

    assert_equal "changelog/releases/1.1.0.yml already exists", error.message
    assert_equal before, File.read(File.join(root, "changelog/releases/1.1.0.yml"))
    assert File.exist?(File.join(root, "changelog/unreleased/add-search.yml"))
  end

  def test_a_version_file_that_cannot_be_written_leaves_everything_untouched
    root = project(VERSIONED, VERSION_FILE => "#{version_rb('1.0.0')}# VERSION = \"1.0.0\"\n")
    add_release(root, "1.0.0")
    add_entry(root, "add-search", "title" => "Add search", "kind" => "added")

    error = assert_raises(Shipnotes::Error) { release(root) }

    assert_includes error.message, "must match its pattern exactly once (found 2)"
    refute File.exist?(File.join(root, "changelog/releases/1.1.0.yml"))
    assert File.exist?(File.join(root, "changelog/unreleased/add-search.yml"))
  end

  def test_a_release_may_not_be_dated_before_the_last_release
    root = project({})
    add_release(root, "1.0.0", date: "2026-11-20")
    add_entry(root, "add-search", "title" => "Add search", "kind" => "added")

    error = assert_raises(Shipnotes::Releaser::Error) { release(root, date: "2026-11-01") }

    assert_equal "release date 2026-11-01 is before the last release (1.0.0, 2026-11-20)", error.message
    assert_equal "1.1.0", release(root, date: "2026-11-20").version
  end

  def test_a_breaking_entry_after_a_minor_pre_release_bumps_major
    root = project({})
    add_release(root, "1.1.0-rc.1")
    add_entry(root, "drop-v1", "title" => "Drop v1", "kind" => "removed")

    assert_equal "2.0.0", release(root).version
  end

  private

    def project(config, files = {})
      root = project_dir
      write_yaml(root, Shipnotes::Config::FILE, config)
      files.each { |path, content| write(root, path, content) }
      root
    end

    def release(root, **options)
      Shipnotes::Releaser.new(Shipnotes::Config.load(root), today: TODAY).call(**options)
    end

    def add_entry(root, slug, data) = write_yaml(root, "changelog/unreleased/#{slug}.yml", data)

    def add_release(root, version, date: "2026-11-01", entry_id: "released-#{version.tr('.', '-')}")
      write_yaml(root, "changelog/releases/#{version}.yml",
                 "release" => version, "date" => date, "version" => version,
                 "entries" => [ { "id" => entry_id, "title" => "Earlier change", "kind" => "fixed" } ])
    end

    def version_rb(version) = "module Demo\n  VERSION = \"#{version}\"\nend\n"

    def snapshot(root)
      Dir.glob("**/*", File::FNM_DOTMATCH, base: root).sort.to_h do |path|
        full = File.join(root, path)
        [ path, File.file?(full) ? File.read(full) : :directory ]
      end
    end
end
