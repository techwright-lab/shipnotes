# frozen_string_literal: true

require "test_helper"

class SmokeTest < Minitest::Test
  def test_default_config_round_trip
    root = project_dir
    status, out, = run_cli(root, "new", "--title", "Add search", "--kind", "added")
    assert_equal 0, status, out
    assert_equal [ "add-search" ], Shipnotes::Repository.new(Shipnotes::Config.load(root)).entries.map(&:id)
  end
end
