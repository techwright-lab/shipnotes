# frozen_string_literal: true

require "test_helper"

class ReleaseTest < Minitest::Test
  def release(id, date) = Shipnotes::Release.new(id: id, date: date, version: nil, entries: [])

  def sorted(*releases) = releases.sort_by { |release| Shipnotes::Release.sort_key(release) }.map(&:id)

  def test_date_decides_first
    assert_equal %w[2.0.0 1.0.0], sorted(release("1.0.0", "2026-02-01"), release("2.0.0", "2026-01-01"))
  end

  def test_date_ids_on_one_day_follow_their_sequence_number_numerically
    assert_equal %w[2026.03.01.2 2026.03.01.10],
                 sorted(release("2026.03.01.10", "2026-03-01"), release("2026.03.01.2", "2026-03-01"))
  end

  def test_version_ids_on_one_day_follow_semver_precedence
    day = "2026-03-01"

    assert_equal %w[1.9.0 1.10.0-rc.1 1.10.0],
                 sorted(release("1.10.0", day), release("1.9.0", day), release("1.10.0-rc.1", day))
  end

  def test_date_ids_come_before_version_ids_on_the_same_day
    day = "2026-03-01"

    assert_equal %w[2026.03.01.1 0.1.0 custom], sorted(release("custom", day), release("0.1.0", day), release("2026.03.01.1", day))
  end
end
