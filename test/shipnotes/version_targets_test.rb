# frozen_string_literal: true

require "test_helper"

class VersionTargetsTest < Minitest::Test
  def setup
    super
    @root = project_dir
  end

  def targets(*files) = Shipnotes::VersionTargets.new(Shipnotes::Config.new(root: @root, data: { "versioning" => { "files" => files } }))

  def ruby_file = { "path" => "lib/gem/version.rb", "pattern" => 'VERSION = "(?<version>[^"]+)"' }

  def read_from_disk(targets) = targets.read { |path| File.exist?(File.join(@root, path)) ? File.read(File.join(@root, path)) : nil }

  def test_paths_and_any
    assert_equal [ "lib/gem/version.rb", "package.json" ], targets(ruby_file, { "path" => "package.json", "json" => "version" }).paths
    refute targets.any?
  end

  def test_read_extracts_each_version_by_label_and_leaves_out_missing_files
    write(@root, "lib/gem/version.rb", "module Gem\n  VERSION = \"1.4.0\"\nend\n")
    write(@root, "VERSION", "1.4.0\n")
    write(@root, "package.json", JSON.generate({ "name" => "x", "meta" => { "version" => "1.3.9" } }))

    versions = read_from_disk(targets(ruby_file, { "path" => "VERSION", "pattern" => "(\\d+\\.\\d+\\.\\d+)" },
                                      { "path" => "package.json", "json" => "meta.version" }, { "path" => "missing.json", "json" => "version" }))

    assert_equal({ "lib/gem/version.rb" => "1.4.0", "VERSION" => "1.4.0", "package.json (meta.version)" => "1.3.9" }, versions)
  end

  def test_read_gives_nil_when_the_pattern_or_key_is_absent
    write(@root, "lib/gem/version.rb", "no version here\n")
    write(@root, "package.json", "{}")

    assert_equal({ "lib/gem/version.rb" => nil, "package.json (version)" => nil },
                 read_from_disk(targets(ruby_file, { "path" => "package.json", "json" => "version" })))
  end

  def test_read_reports_invalid_json
    write(@root, "package.json", "{ nope")

    error = assert_raises(Shipnotes::VersionTargets::Error) { read_from_disk(targets({ "path" => "package.json", "json" => "version" })) }
    assert_match(/\Apackage\.json is not valid JSON: /, error.message)
  end

  def test_write_replaces_only_the_version_group
    write(@root, "lib/gem/version.rb", "module Gem\n  VERSION = \"1.4.0\"\n  NAME = \"gem\"\nend\n")

    targets(ruby_file).write(@root, "1.5.0")

    assert_equal "module Gem\n  VERSION = \"1.5.0\"\n  NAME = \"gem\"\nend\n", File.read(File.join(@root, "lib/gem/version.rb"))
  end

  def test_write_with_an_unnamed_group_replaces_that_group
    write(@root, "VERSION", "v1.4.0\n")

    targets({ "path" => "VERSION", "pattern" => "v(\\d+\\.\\d+\\.\\d+)" }).write(@root, "2.0.0")

    assert_equal "v2.0.0\n", File.read(File.join(@root, "VERSION"))
  end

  def test_write_refuses_a_pattern_that_matches_zero_or_two_times
    write(@root, "lib/gem/version.rb", "nothing\n")
    error = assert_raises(Shipnotes::VersionTargets::Error) { targets(ruby_file).write(@root, "1.5.0") }
    assert_equal "lib/gem/version.rb must match its pattern exactly once (found 0)", error.message

    twice = "VERSION = \"1.4.0\"\nVERSION = \"1.4.0\"\n"
    write(@root, "lib/gem/version.rb", twice)
    error = assert_raises(Shipnotes::VersionTargets::Error) { targets(ruby_file).write(@root, "1.5.0") }
    assert_equal "lib/gem/version.rb must match its pattern exactly once (found 2)", error.message
    assert_equal twice, File.read(File.join(@root, "lib/gem/version.rb"))
  end

  def test_write_sets_a_nested_json_key_and_keeps_the_rest
    write(@root, "openapi.json", JSON.generate({ "openapi" => "3.1.0", "info" => { "title" => "API", "version" => "1.0.0" } }))

    targets({ "path" => "openapi.json", "json" => "info.version" }).write(@root, "1.1.0")

    text = File.read(File.join(@root, "openapi.json"))
    assert_equal({ "openapi" => "3.1.0", "info" => { "title" => "API", "version" => "1.1.0" } }, JSON.parse(text))
    assert text.end_with?("}\n")
  end

  def test_write_refuses_a_json_path_that_does_not_exist
    write(@root, "openapi.json", JSON.generate({ "info" => { "title" => "API" } }))

    error = assert_raises(Shipnotes::VersionTargets::Error) { targets({ "path" => "openapi.json", "json" => "info.version" }).write(@root, "1.1.0") }
    assert_equal "openapi.json has no info.version", error.message
  end

  def test_write_refuses_a_missing_file
    error = assert_raises(Shipnotes::VersionTargets::Error) { targets(ruby_file).write(@root, "1.5.0") }
    assert_equal "lib/gem/version.rb does not exist", error.message
  end
end
