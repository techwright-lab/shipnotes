# frozen_string_literal: true

require "test_helper"

class SemverTest < Minitest::Test
  Semver = Shipnotes::Semver

  def test_parse_reads_core_and_pre_release
    version = Semver.parse("1.20.3-rc.1")

    assert_equal [ 1, 20, 3, "rc.1" ], [ version.major, version.minor, version.patch, version.pre ]
    assert_equal "1.20.3-rc.1", version.to_s
    assert_equal "1.20.3", Semver.parse("1.20.3").to_s
  end

  def test_parse_rejects_what_is_not_major_minor_patch
    [ "1.2", "v1.2.3", "01.2.3", "1.02.3", "1.2.3-", "1.2.3-rc..1", "", nil ].each do |value|
      error = assert_raises(Shipnotes::Error) { Semver.parse(value) }
      assert_equal "#{value.inspect} is not a MAJOR.MINOR.PATCH version", error.message
      refute Semver.valid?(value), "#{value.inspect} should be invalid"
    end
  end

  # semver.org §9: pre-release identifiers are [0-9A-Za-z-]; "1.0.0-x-y-z.--"
  # is the spec's own example of a valid version.
  def test_pre_release_identifiers_may_contain_hyphens
    assert Semver.valid?("1.0.0-x-y-z.--")
    assert_equal "rc-1", Semver.parse("1.0.0-rc-1").pre
  end

  def test_numeric_pre_release_identifiers_have_no_leading_zeros
    refute Semver.valid?("1.0.0-01")
    assert Semver.valid?("1.0.0-0a")
  end

  def test_core_versions_compare_numerically
    assert_operator Semver.parse("1.10.0"), :>, Semver.parse("1.9.0")
    assert_operator Semver.parse("2.0.0"), :>, Semver.parse("1.99.99")
    assert_operator Semver.parse("1.0.10"), :>, Semver.parse("1.0.2")
    assert_equal Semver.parse("1.2.3"), Semver.parse("1.2.3")
  end

  def test_pre_release_precedence_follows_semver_section_11
    ordered = %w[1.0.0-alpha 1.0.0-alpha.1 1.0.0-alpha.beta 1.0.0-beta 1.0.0-beta.2 1.0.0-beta.11 1.0.0-rc.1 1.0.0]

    assert_equal ordered, ordered.reverse.shuffle(random: Random.new(7)).map { |value| Semver.parse(value) }.sort.map(&:to_s)
  end

  def test_pre_release_ranks_below_its_core_but_above_the_previous_core
    assert_operator Semver.parse("2.0.0-rc.1"), :<, Semver.parse("2.0.0")
    assert_operator Semver.parse("2.0.0-rc.1"), :>, Semver.parse("1.9.9")
  end

  def test_compares_only_with_semver
    assert_nil Semver.parse("1.0.0") <=> "1.0.0"
  end

  def test_bump_resets_lower_levels
    version = Semver.parse("1.2.3")

    assert_equal "2.0.0", version.bump(:major).to_s
    assert_equal "1.3.0", version.bump(:minor).to_s
    assert_equal "1.2.4", version.bump(:patch).to_s
    assert_nil version.bump(nil)
  end

  def test_bump_from_a_pre_release_lands_on_its_core
    %i[major minor patch].each do |level|
      assert_equal "2.0.0", Semver.parse("2.0.0-rc.1").bump(level).to_s
    end
  end

  def test_bump_rejects_an_unknown_level
    assert_raises(ArgumentError) { Semver.parse("1.0.0").bump(:huge) }
  end
  # npm semver: a pre-release lands on its core only when the core already carries the level.
  def test_bump_from_a_pre_release_whose_core_is_below_the_level
    assert_equal "2.0.0", Semver.parse("1.1.0-rc.1").bump(:major).to_s
    assert_equal "1.1.0", Semver.parse("1.1.0-rc.1").bump(:minor).to_s
    assert_equal "1.2.0", Semver.parse("1.1.1-rc.1").bump(:minor).to_s
    assert_equal "1.1.1", Semver.parse("1.1.1-rc.1").bump(:patch).to_s
  end
end
