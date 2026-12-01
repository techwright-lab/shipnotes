# frozen_string_literal: true

require "test_helper"

class RendererTest < Minitest::Test
  def setup
    super
    @root = project_dir
  end

  def configure(data = {}) = write_yaml(@root, ".shipnotes.yml", data)

  def renderer = Shipnotes::Renderer.new(Shipnotes::Config.load(@root))

  def write_release(id, date, entries, version: id)
    data = { "release" => id, "date" => date }
    data["version"] = version if version
    write_yaml(@root, "changelog/releases/#{id}.yml", data.merge("entries" => entries))
  end

  def text_lines(markdown) = markdown.lines.map(&:rstrip).reject(&:empty?)

  def test_changelog_lists_releases_newest_first_grouped_in_enum_order
    write_release("1.0.0", "2026-01-10", [ { "id" => "a", "title" => "Fix login", "kind" => "fixed" },
                                           { "id" => "b", "title" => "Drop v1", "kind" => "removed" },
                                           { "id" => "c", "title" => "Add search", "kind" => "added" } ])
    write_release("1.1.0", "2026-02-10", [ { "id" => "d", "title" => "Patch XSS", "kind" => "security" } ])

    assert_equal [ "# Changelog",
                   "## [1.1.0] - 2026-02-10", "### Security", "- Patch XSS",
                   "## [1.0.0] - 2026-01-10", "### Added", "- Add search", "### Removed", "- Drop v1", "### Fixed", "- Fix login" ],
                 text_lines(renderer.changelog)
  end

  def test_markdown_shape_has_blank_lines_around_headings_and_no_runs_of_blank_lines
    write_release("1.0.0", "2026-01-10", [ { "id" => "a", "title" => "Add search", "kind" => "added" } ])

    markdown = renderer.changelog

    assert markdown.start_with?("# Changelog\n\n## [1.0.0] - 2026-01-10\n\n### Added\n\n- Add search\n")
    refute_match(/\n{3,}/, markdown)
  end

  def test_details_appear_indented_under_the_title
    write_release("1.0.0", "2026-01-10", [ { "id" => "a", "title" => "Add search", "kind" => "added",
                                             "body" => "A search box.\nIt finds pages.\n" } ])

    assert_includes renderer.changelog, "- Add search\n\n  A search box.\n  It finds pages.\n"
  end

  def test_unreleased_section_only_when_asked
    write_release("1.0.0", "2026-01-10", [ { "id" => "a", "title" => "Old", "kind" => "fixed" } ])
    write_yaml(@root, "changelog/unreleased/new.yml", { "title" => "New thing", "kind" => "added" })

    refute_includes renderer.changelog, "Unreleased"
    assert_equal [ "# Changelog", "## [Unreleased]", "### Added", "- New thing", "## [1.0.0] - 2026-01-10", "### Fixed", "- Old" ],
                 text_lines(renderer.changelog(unreleased: true))
  end

  def test_internal_entries_are_left_out_and_empty_releases_dropped
    configure("fields" => { "title" => { "required" => true }, "kind" => { "type" => "enum", "values" => %w[added fixed] },
                            "audience" => { "type" => "enum", "values" => %w[public internal], "default" => "public" } },
              "publication" => { "audience_field" => "audience" })
    write_release("1.0.0", "2026-01-10", [ { "id" => "a", "title" => "Public fix", "kind" => "fixed" },
                                           { "id" => "b", "title" => "Rotate keys", "kind" => "fixed", "audience" => "internal" } ])
    write_release("1.1.0", "2026-02-10", [ { "id" => "c", "title" => "Ops only", "kind" => "added", "audience" => "internal" } ])
    write_yaml(@root, "changelog/unreleased/d.yml", { "title" => "Hidden", "kind" => "added", "audience" => "internal" })

    markdown = renderer.changelog(unreleased: true)

    assert_equal [ "# Changelog", "## [1.0.0] - 2026-01-10", "### Fixed", "- Public fix" ], text_lines(markdown)
  end

  def test_custom_headings_and_title
    configure("render" => { "title" => "Release notes", "headings" => { "added" => "New", "fixed" => "Bug fixes" } })
    write_release("1.0.0", "2026-01-10", [ { "id" => "a", "title" => "A", "kind" => "fixed" },
                                           { "id" => "b", "title" => "B", "kind" => "added" },
                                           { "id" => "c", "title" => "C", "kind" => "security" } ])

    assert_equal [ "# Release notes", "## [1.0.0] - 2026-01-10", "### New", "- B", "### Bug fixes", "- A", "### Security", "- C" ],
                 text_lines(renderer.changelog)
  end

  def test_grouping_by_a_free_text_field_sorts_its_values
    configure("fields" => { "title" => { "required" => true }, "kind" => { "type" => "enum", "values" => [ "x" ] }, "area" => {} },
              "render" => { "group_by" => "area" })
    write_release("1.0.0", "2026-01-10", [ { "id" => "a", "title" => "A", "kind" => "x", "area" => "web_app" },
                                           { "id" => "b", "title" => "B", "kind" => "x", "area" => "billing" } ])

    assert_equal [ "# Changelog", "## [1.0.0] - 2026-01-10", "### Billing", "- B", "### Web app", "- A" ], text_lines(renderer.changelog)
  end

  def test_without_group_by_entries_are_listed_without_headings
    configure("render" => { "group_by" => nil })
    write_release("1.0.0", "2026-01-10", [ { "id" => "a", "title" => "A", "kind" => "fixed" }, { "id" => "b", "title" => "B", "kind" => "added" } ])

    assert_equal [ "# Changelog", "## [1.0.0] - 2026-01-10", "- A", "- B" ], text_lines(renderer.changelog)
  end

  def test_date_named_release_shows_its_version
    configure("versioning" => { "release_id" => "date" })
    write_release("2026.01.10.1", "2026-01-10", [ { "id" => "a", "title" => "A", "kind" => "fixed" } ], version: "1.4.0")
    write_release("2026.01.11.1", "2026-01-11", [ { "id" => "b", "title" => "B", "kind" => "fixed" } ], version: nil)

    lines = text_lines(renderer.changelog)

    assert_includes lines, "## [2026.01.10.1] - 2026-01-10 (1.4.0)"
    assert_includes lines, "## [2026.01.11.1] - 2026-01-11"
  end

  def test_notes_render_one_release_with_second_level_headings
    write_release("1.0.0", "2026-01-10", [ { "id" => "a", "title" => "Fix", "kind" => "fixed" }, { "id" => "b", "title" => "Add", "kind" => "added" } ])
    config = Shipnotes::Config.load(@root)
    release = Shipnotes::Repository.new(config).releases.first

    notes = Shipnotes::Renderer.new(config).notes(release)

    assert notes.start_with?("## Added")
    assert notes.end_with?("- Fix\n")
    refute notes.end_with?("\n\n")
    assert_equal [ "## Added", "- Add", "## Fixed", "- Fix" ], text_lines(notes)
  end

  def test_custom_template_renders_with_view_helpers
    write(@root, "config/changelog.md.erb", "<%= title %>|<% releases.each do |r| %><%= r.id %>:<%= r.entries.map(&:title).join(',') %><% end %>\n")
    configure("render" => { "template" => "config/changelog.md.erb" })
    write_release("1.0.0", "2026-01-10", [ { "id" => "a", "title" => "A", "kind" => "fixed" } ])

    assert_equal "Changelog|1.0.0:A\n", renderer.changelog
  end

  def test_missing_custom_template_is_an_error
    configure("render" => { "template" => "config/missing.erb" })

    error = assert_raises(Shipnotes::Error) { renderer.changelog }
    assert_equal "render template config/missing.erb does not exist", error.message
  end

  def test_write_creates_the_output_file
    configure("render" => { "output" => "docs/CHANGES.md" })
    write_release("1.0.0", "2026-01-10", [ { "id" => "a", "title" => "A", "kind" => "fixed" } ])

    assert_equal "docs/CHANGES.md", renderer.write
    assert_equal renderer.changelog, File.read(File.join(@root, "docs/CHANGES.md"))
  end

  def test_write_does_nothing_when_output_is_null
    configure("render" => { "output" => nil })

    assert_nil renderer.write
    refute File.exist?(File.join(@root, "CHANGELOG.md"))
  end
end
