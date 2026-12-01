# frozen_string_literal: true

require "test_helper"

class InitTest < Minitest::Test
  def setup
    super
    @root = project_dir
  end

  def test_writes_a_loadable_config_and_the_entry_folders
    created = Shipnotes::Init.new(@root).call

    assert_equal [ ".shipnotes.yml", "changelog/unreleased/", "changelog/releases/" ], created
    assert File.file?(File.join(@root, "changelog/unreleased/.keep"))
    assert File.file?(File.join(@root, "changelog/releases/.keep"))
    config = Shipnotes::Config.load(@root)
    assert_equal %w[title kind body bump], config.fields.keys
    refute config.surfaces?
    assert config.versioning.version_ids?
    assert_empty config.versioning.files
    assert_empty Shipnotes::Repository.new(config).problems
  end

  def test_refuses_to_overwrite_an_existing_config
    write(@root, ".shipnotes.yml", "directory: mine\n")

    error = assert_raises(Shipnotes::Error) { Shipnotes::Init.new(@root).call }
    assert_equal ".shipnotes.yml already exists", error.message
    assert_equal "directory: mine\n", File.read(File.join(@root, ".shipnotes.yml"))
  end

  def test_keeps_an_existing_keep_file
    write(@root, "changelog/releases/.keep", "mine")

    Shipnotes::Init.new(@root).call

    assert_equal "mine", File.read(File.join(@root, "changelog/releases/.keep"))
  end

  def test_rails_adds_an_app_surface_and_date_releases
    Shipnotes::Init.new(@root, rails: true).call
    config = Shipnotes::Config.load(@root)
    app = config.surface("app")

    assert app.match?("app/views/home/index.html.erb")
    assert app.match?("config/routes.rb")
    refute app.match?("app/views/admin/users.html.erb")
    refute app.match?("app/models/user.rb")
    refute config.versioning.version_ids?
    assert_equal "surfaces", config.check.require_entry
  end

  def test_version_file_is_wired_with_a_pattern_that_reads_and_writes_it
    write(@root, "lib/my_gem/version.rb", "module MyGem\n  VERSION = \"0.3.1\"\nend\n")

    Shipnotes::Init.new(@root, rails: true, version_file: "lib/my_gem/version.rb").call
    config = Shipnotes::Config.load(@root)
    targets = Shipnotes::VersionTargets.new(config)

    assert config.versioning.version_ids?
    assert_equal({ "lib/my_gem/version.rb" => "0.3.1" }, targets.read { |path| File.read(File.join(@root, path)) })
    targets.write(@root, "0.4.0")
    assert_includes File.read(File.join(@root, "lib/my_gem/version.rb")), "VERSION = \"0.4.0\""
  end
end
