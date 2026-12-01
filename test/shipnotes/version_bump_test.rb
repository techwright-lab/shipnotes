# frozen_string_literal: true

require "test_helper"

class VersionBumpTest < Minitest::Test
  def bump(data = {}) = Shipnotes::VersionBump.new(Shipnotes::Config.new(root: project_dir, data: data).versioning)

  def surfaced(extra = {})
    { "surfaces" => { "api" => { "paths" => [ "api/**" ] }, "app" => { "paths" => [ "app/**" ] } } }.merge(extra)
  end

  def test_default_levels_follow_keep_a_changelog
    levels = %w[added changed deprecated removed fixed security].to_h { |kind| [ kind, bump.level_for(entry("x", kind: kind)) ] }

    assert_equal({ "added" => :minor, "changed" => :minor, "deprecated" => :minor, "removed" => :major,
                   "fixed" => :patch, "security" => :patch }, levels)
  end

  def test_explicit_bump_wins_over_the_field
    assert_equal :patch, bump.level_for(entry("x", kind: "removed", bump: "patch"))
    assert_nil bump.level_for(entry("x", kind: "removed", bump: "none"))
  end

  def test_a_value_without_a_level_does_not_bump
    assert_nil bump({ "versioning" => { "bump" => { "field" => "kind", "levels" => { "added" => "minor" } } } })
      .level_for(entry("x", kind: "fixed"))
  end

  def test_no_bump_field_means_only_explicit_bumps_count
    versioning = bump({ "versioning" => { "bump" => {} } })

    assert_nil versioning.level_for(entry("x", kind: "removed"))
    assert_equal :minor, versioning.level_for(entry("x", kind: "removed", bump: "minor"))
  end

  def test_list_field_takes_its_highest_level
    config = { "fields" => { "title" => {}, "kind" => { "type" => "list", "values" => %w[added fixed removed] } },
               "versioning" => { "bump" => { "field" => "kind", "levels" => { "added" => "minor", "fixed" => "patch", "removed" => "major" } } } }

    assert_equal :minor, bump(config).level_for(entry("x", kind: %w[fixed added]))
  end

  def test_bump_surfaces_limit_which_entries_bump
    versioning = bump(surfaced("versioning" => { "bump" => { "field" => "kind", "levels" => { "added" => "minor" }, "surfaces" => [ "api" ] } }))

    assert_nil versioning.level_for(entry("x", kind: "added", surfaces: [ "app" ]))
    assert_equal :minor, versioning.level_for(entry("x", kind: "added", surfaces: %w[app api]))
    assert_equal :major, versioning.level_for(entry("x", kind: "added", surfaces: [ "app" ], bump: "major"))
  end

  def test_level_is_the_highest_across_entries
    entries = [ entry("a", kind: "fixed"), entry("b", kind: "added"), entry("c", kind: "security") ]

    assert_equal :minor, bump.level(entries)
    assert_equal :major, bump.level(entries + [ entry("d", kind: "removed") ])
    assert_nil bump.level([ entry("a", kind: "fixed", bump: "none") ])
    assert_nil bump.level([])
  end

  def test_next_version_applies_the_level
    assert_equal "2.0.0", bump.next_version("1.4.2", [ entry("a", kind: "removed"), entry("b", kind: "fixed") ])
    assert_equal "1.5.0", bump.next_version("1.4.2", [ entry("a", kind: "added") ])
    assert_equal "1.4.3", bump.next_version("1.4.2", [ entry("a", kind: "fixed") ])
  end

  def test_version_named_releases_take_at_least_a_patch
    assert_equal "1.4.3", bump.next_version("1.4.2", [ entry("a", kind: "fixed", bump: "none") ])
    assert_equal "1.4.3", bump.next_version("1.4.2", [])
  end

  def test_date_named_releases_keep_the_version_when_nothing_bumps
    dated = bump({ "versioning" => { "release_id" => "date" } })

    assert_nil dated.next_version("1.4.2", [ entry("a", kind: "fixed", bump: "none") ])
    assert_equal "1.5.0", dated.next_version("1.4.2", [ entry("a", kind: "added") ])
  end

  def test_next_version_from_a_pre_release_lands_on_its_core
    assert_equal "2.0.0", bump.next_version("2.0.0-rc.2", [ entry("a", kind: "removed") ])
    assert_equal "2.0.0", bump.next_version("2.0.0-rc.2", [ entry("a", kind: "fixed") ])
  end
end
