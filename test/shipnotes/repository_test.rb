# frozen_string_literal: true

require "test_helper"

class RepositoryTest < Minitest::Test
  def setup
    super
    @root = project_dir
  end

  def repository = Shipnotes::Repository.new(Shipnotes::Config.load(@root))

  def write_entry(id, title: "Change #{id}", kind: "fixed")
    write_yaml(@root, "changelog/unreleased/#{id}.yml", { "title" => title, "kind" => kind })
  end

  def write_release(id, date:, entry_ids:, version: id)
    data = { "release" => id, "date" => date }
    data["version"] = version if version
    data["entries"] = entry_ids.map { |entry_id| { "id" => entry_id, "title" => "Change #{entry_id}", "kind" => "fixed" } }
    write_yaml(@root, "changelog/releases/#{id}.yml", data)
  end

  def problem_strings = repository.problems.map(&:to_s)

  def test_entries_are_the_unreleased_yml_files_named_by_their_slug
    write_entry("add-search", title: "Add search", kind: "added")
    write_entry("fix-crash")
    write(@root, "changelog/unreleased/notes.txt", "x")
    write_yaml(@root, "changelog/unreleased/nested/deep.yml", { "title" => "Deep", "kind" => "fixed" })

    entries = repository.entries

    assert_equal %w[add-search fix-crash], entries.map(&:id).sort
    assert_equal "Add search", entries.find { |entry| entry.id == "add-search" }.title
  end

  def test_entries_skip_files_that_are_not_mappings_or_not_yaml
    write(@root, "changelog/unreleased/list.yml", "- a\n")
    write(@root, "changelog/unreleased/broken.yml", "title: [\n")
    write_entry("ok")

    assert_equal [ "ok" ], repository.entries.map(&:id)
  end

  def test_releases_are_ordered_oldest_first_and_invalid_ones_left_out
    write_release("1.10.0", date: "2026-03-01", entry_ids: [ "c" ])
    write_release("1.9.0", date: "2026-02-01", entry_ids: [ "b" ])
    write_release("1.2.0", date: "2026-01-01", entry_ids: [ "a" ])
    write_release("2.0.0", date: "2026-04-01", entry_ids: [])

    assert_equal %w[1.2.0 1.9.0 1.10.0], repository.releases.map(&:id)
    assert_equal "1.10.0", repository.last_version
    assert_equal %w[a b c], repository.released_entries.keys.sort
  end

  def test_last_version_skips_releases_without_a_version
    write_release("1.0.0", date: "2026-01-01", entry_ids: [ "a" ])
    write_release("2026.02.01.1", date: "2026-02-01", entry_ids: [ "b" ], version: nil)

    assert_equal "1.0.0", repository.last_version
  end

  def test_last_version_is_nil_without_releases
    assert_nil repository.last_version
  end

  def test_clean_directory_has_no_problems
    write_entry("fix-crash")
    write_release("1.0.0", date: "2026-01-01", entry_ids: [ "a" ])

    assert_empty repository.problems
  end

  def test_dotfiles_are_ignored
    write_entry("fix-crash")
    write(@root, "changelog/.DS_Store", "\x00\x01")
    write(@root, "changelog/unreleased/.DS_Store", "\x00\x01")
    write(@root, "changelog/releases/.keep", "")

    assert_empty repository.problems
  end

  def test_files_in_the_wrong_place_or_of_the_wrong_kind
    write(@root, "changelog/notes.md", "x")
    write_yaml(@root, "changelog/stray.yml", { "title" => "x" })

    assert_equal [ "changelog/notes.md: only .yml files belong in changelog/",
                   "changelog/stray.yml: belongs in changelog/unreleased/ or changelog/releases/" ], problem_strings
  end

  def test_unreleased_file_name_must_be_a_slug_and_its_data_valid
    write_yaml(@root, "changelog/unreleased/Fix_Crash.yml", { "title" => "Fix", "kind" => "oops" })

    assert_equal [ "changelog/unreleased/Fix_Crash.yml: file name must be a lowercase slug (a-z, 0-9, -)",
                   "changelog/unreleased/Fix_Crash.yml: kind must be one of added, changed, deprecated, removed, fixed, security" ],
                 problem_strings
  end

  def test_invalid_yaml_is_reported
    write(@root, "changelog/unreleased/broken.yml", "title: [\n")

    problems = problem_strings
    assert_equal 1, problems.size
    assert_match %r{\Achangelog/unreleased/broken\.yml: is not valid YAML: }, problems.first
  end

  def test_release_schema_errors_are_reported
    write_release("1.0.0", date: "2026-01-01", entry_ids: [ "a" ], version: "1.0.1")

    assert_equal [ "changelog/releases/1.0.0.yml: version \"1.0.1\" does not match release 1.0.0" ], problem_strings
  end

  def test_an_entry_id_in_two_releases_is_a_problem
    write_release("1.0.0", date: "2026-01-01", entry_ids: %w[a shared])
    write_release("1.1.0", date: "2026-02-01", entry_ids: %w[shared b])

    assert_equal [ "changelog/releases/1.1.0.yml: entry shared is already in release 1.0.0" ], problem_strings
  end

  def test_an_unreleased_id_that_is_already_released_is_a_problem
    write_release("1.0.0", date: "2026-01-01", entry_ids: [ "fix-crash" ])
    write_entry("fix-crash")

    assert_equal [ "changelog/unreleased/fix-crash.yml: id fix-crash is already in release 1.0.0; pick a new file name" ], problem_strings
  end

  def test_custom_directory
    write_yaml(@root, ".shipnotes.yml", { "directory" => "notes" })
    write_yaml(@root, "notes/unreleased/a.yml", { "title" => "A", "kind" => "added" })
    write(@root, "notes/readme.txt", "x")

    assert_equal [ "a" ], repository.entries.map(&:id)
    assert_equal [ "notes/readme.txt: only .yml files belong in notes/" ], problem_strings
  end
end
