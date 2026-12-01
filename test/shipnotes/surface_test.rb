# frozen_string_literal: true

require "test_helper"

class SurfaceTest < Minitest::Test
  def matches?(pattern, path) = Shipnotes::Surface.glob_match?(pattern, path)

  def surface(paths: [], exclude: [], contract: nil)
    Shipnotes::Surface.new(key: "app", title: "App", description: nil, paths: paths, exclude: exclude, contract: contract)
  end

  def trigger(paths) = Shipnotes::Trigger.new(name: "flag", pattern: /Flag/, paths: paths, surface: nil)

  def test_plain_path_matches_the_file_or_anything_under_that_directory
    assert matches?("config/routes.rb", "config/routes.rb")
    assert matches?("app/views", "app/views/home/index.html.erb")
    assert matches?("app/views/", "app/views/home.erb")
    assert matches?("./app/views", "app/views/home.erb")
    refute matches?("app/views", "app/views_old/home.erb")
    refute matches?("config/routes.rb", "config/routes.rb.bak")
  end

  def test_double_star_suffix_matches_everything_below_at_any_depth
    assert matches?("app/views/**", "app/views/home.erb")
    assert matches?("app/views/**", "app/views/admin/users/index.html.erb")
    assert matches?("app/views/**", "app/views/.hidden")
    refute matches?("app/views/**", "app/viewsx/home.erb")
    refute matches?("app/views/**", "lib/app/views/home.erb")
  end

  def test_single_star_stays_within_one_directory
    assert matches?("*.md", "README.md")
    refute matches?("*.md", "docs/guide.md")
    assert matches?("**/*.md", "docs/guide.md")
    assert matches?("lib/*.rb", "lib/a.rb")
    refute matches?("lib/*.rb", "lib/deep/a.rb")
  end

  def test_braces_and_character_classes
    assert matches?("config/{routes,schema}.rb", "config/schema.rb")
    refute matches?("config/{routes,schema}.rb", "config/puma.rb")
    assert matches?("db/migrate/202[0-9]*.rb", "db/migrate/20260101_add.rb")
  end

  def test_exclude_wins_over_paths
    app = surface(paths: [ "app/views/**" ], exclude: [ "app/views/admin/**" ])

    assert app.match?("app/views/home.erb")
    refute app.match?("app/views/admin/users.erb")
    refute app.match?("lib/tasks/a.rake")
  end

  def test_contract_file_always_belongs_to_its_surface
    api = surface(exclude: [ "**/*.json" ], contract: Shipnotes::Surface::Contract.new(file: "openapi.json", differ: "openapi"))

    assert api.match?("openapi.json")
    refute api.match?("other.json")
  end

  def test_trigger_without_paths_matches_every_path
    assert trigger([]).path_match?("anything/at/all.rb")
  end

  def test_trigger_with_paths_matches_only_those
    flags = trigger([ "app", "config/**" ])

    assert flags.path_match?("app/models/user.rb")
    assert flags.path_match?("config/initializers/flipper.rb")
    refute flags.path_match?("lib/flags.rb")
  end
end
