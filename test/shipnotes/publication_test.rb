# frozen_string_literal: true

require "test_helper"

class PublicationTest < Minitest::Test
  AUDIENCE = { "type" => "enum", "values" => %w[public internal] }.freeze

  def setup
    super
    @root = project_dir
  end

  def configure(audience: AUDIENCE, flag: false, surfaces: false)
    fields = { "title" => { "required" => true }, "kind" => { "type" => "enum", "values" => %w[added fixed] } }
    fields["audience"] = audience if audience
    fields["flag"] = { "type" => "string" } if flag
    data = { "fields" => fields, "publication" => { "audience_field" => audience && "audience", "flag_field" => flag ? "flag" : nil } }
    data["surfaces"] = { "api" => { "paths" => [ "api/**" ] }, "app" => { "paths" => [ "app/**" ] } } if surfaces
    write_yaml(@root, ".shipnotes.yml", data)
  end

  def write_release(id, date, *entries)
    write_yaml(@root, "changelog/releases/#{id}.yml", { "release" => id, "date" => date, "version" => id,
                                                        "entries" => entries.map { |entry| { "kind" => "added" }.merge(entry) } })
  end

  def publication(flag_enabled: nil)
    Shipnotes::Publication.new(Shipnotes::Config.load(@root), flag_enabled: flag_enabled)
  end

  def test_releases_are_newest_first_with_internal_entries_left_out
    configure
    write_release("1.0.0", "2026-01-01", { "id" => "a", "title" => "A", "audience" => "public" },
                  { "id" => "secret", "title" => "Secret", "audience" => "internal" })
    write_release("1.1.0", "2026-02-01", { "id" => "b", "title" => "B", "audience" => "public" })
    write_release("1.2.0", "2026-03-01", { "id" => "ops", "title" => "Ops", "audience" => "internal" })

    releases = publication.releases

    assert_equal %w[1.1.0 1.0.0], releases.map(&:id)
    assert_equal [ [ "b" ], [ "a" ] ], releases.map { |release| release.entries.map(&:id) }
    assert_equal %w[b a], publication.entries.map(&:id)
  end

  def test_without_an_audience_field_every_entry_is_public
    configure(audience: nil)
    write_release("1.0.0", "2026-01-01", { "id" => "a", "title" => "A" })

    assert_equal [ "a" ], publication.entries.map(&:id)
  end

  def test_an_entry_without_an_audience_takes_the_field_default
    configure(audience: AUDIENCE.merge("default" => "public"))
    write_release("1.0.0", "2026-01-01", { "id" => "a", "title" => "A" }, { "id" => "b", "title" => "B", "audience" => "internal" })

    assert_equal [ "a" ], publication.entries.map(&:id)
  end

  def test_an_entry_without_an_audience_and_no_default_is_not_public
    configure
    write_release("1.0.0", "2026-01-01", { "id" => "a", "title" => "A" }, { "id" => "b", "title" => "B", "audience" => "public" })

    assert_equal [ "b" ], publication.entries.map(&:id)
    refute publication.public?(entry("c", title: "C"))
  end

  def test_public_values_are_configurable
    configure(audience: { "type" => "enum", "values" => %w[everyone partners staff] })
    data = YAML.load_file(File.join(@root, ".shipnotes.yml"))
    data["publication"]["public_values"] = %w[everyone partners]
    write_yaml(@root, ".shipnotes.yml", data)

    assert publication.public?(entry("a", audience: "partners"))
    refute publication.public?(entry("b", audience: "staff"))
  end

  def test_surface_filter_keeps_releases_with_a_public_entry_on_that_surface
    configure(surfaces: true)
    write_release("1.0.0", "2026-01-01", { "id" => "a", "title" => "A", "audience" => "public", "surfaces" => [ "api" ] },
                  { "id" => "b", "title" => "B", "audience" => "public", "surfaces" => [ "app" ] })
    write_release("1.1.0", "2026-02-01", { "id" => "c", "title" => "C", "audience" => "internal", "surfaces" => [ "api" ] })

    assert_equal [ "a" ], publication.entries(surface: "api").map(&:id)
    assert_equal [ "1.0.0" ], publication.releases(surface: :api).map(&:id)
    assert_equal %w[a b], publication.entries(surface: %w[api app]).map(&:id)
  end

  def test_status_without_a_flag_field_is_released
    configure

    assert_equal "released", publication(flag_enabled: ->(_flag) { false }).status(entry("a", title: "A"))
  end

  def test_status_follows_the_flag_callable
    configure(flag: true)
    asked = []
    enabled = lambda do |flag|
      asked << flag
      flag == "search_v2"
    end

    assert_equal "released", publication(flag_enabled: enabled).status(entry("a", flag: "search_v2"))
    assert_equal "pending", publication(flag_enabled: enabled).status(entry("b", flag: "dark_mode"))
    assert_equal %w[search_v2 dark_mode], asked
  end

  def test_status_is_released_when_the_entry_has_no_flag_or_nothing_can_check_it
    configure(flag: true)

    assert_equal "released", publication(flag_enabled: ->(_flag) { false }).status(entry("a", flag: " "))
    assert_equal "released", publication.status(entry("b", flag: "dark_mode"))
  end
end
