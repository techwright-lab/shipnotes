# frozen_string_literal: true

require "test_helper"
require_relative "../dummy/config/environment"
require "rails/test_help"
require "rails/generators/test_case"
require "rake"
require "generators/shipnotes/views/views_generator"

class ViewsGeneratorTest < Rails::Generators::TestCase
  tests Shipnotes::Generators::ViewsGenerator
  destination File.join(Dir.tmpdir, "shipnotes-views-generator-#{Process.pid}")
  setup :prepare_destination

  ENGINE_VIEWS = File.expand_path("../../app/views", __dir__)

  test "copies every changelog view, unchanged, to the path that overrides the engine's" do
    run_generator

    %w[index.html.erb index.atom.builder _header.html.erb _nav.html.erb _release.html.erb _entry.html.erb _pagination.html.erb _empty.html.erb].each do |name|
      assert_file "app/views/shipnotes/releases/#{name}", File.read(File.join(ENGINE_VIEWS, "shipnotes/releases", name))
    end
    assert_file "app/views/shipnotes/_styles.html.erb"
    assert_no_file "app/views/layouts/shipnotes/application.html.erb"
  end

  test "--only copies the named views and --layout adds the layout" do
    run_generator %w[--only entry styles --layout]

    assert_file "app/views/shipnotes/releases/_entry.html.erb"
    assert_file "app/views/shipnotes/_styles.html.erb"
    assert_file "app/views/layouts/shipnotes/application.html.erb"
    assert_no_file "app/views/shipnotes/releases/_release.html.erb"
    assert_no_file "app/views/shipnotes/releases/index.html.erb"
  end

  test "an unknown view name copies nothing and names the choices" do
    error = capture(:stderr) { run_generator %w[--only entry headr] }

    assert_match "unknown view: headr", error
    assert_match "header", error
    assert_no_file "app/views/shipnotes/releases/_entry.html.erb"
  end

  test "the shipnotes:views rake task copies into the app once, with ONLY and LAYOUT" do
    Rails.application.load_tasks if Rake::Task.tasks.empty?
    task = Rake::Task["shipnotes:views"]
    assert_equal 1, task.actions.size

    saved_root = Rails.application.config.root
    Rails.application.config.root = destination_root
    with_env("ONLY" => "entry, release", "LAYOUT" => "1") { capture(:stdout) { task.execute } }

    assert_file "app/views/shipnotes/releases/_entry.html.erb"
    assert_file "app/views/shipnotes/releases/_release.html.erb"
    assert_file "app/views/layouts/shipnotes/application.html.erb"
    assert_no_file "app/views/shipnotes/releases/index.html.erb"
  ensure
    Rails.application.config.root = saved_root if saved_root
  end

  private

    def with_env(values)
      saved = values.keys.to_h { |key| [ key, ENV[key] ] }
      values.each { |key, value| ENV[key] = value }
      yield
    ensure
      saved.each { |key, value| ENV[key] = value }
    end
end
