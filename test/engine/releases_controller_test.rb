# frozen_string_literal: true

require "test_helper"
require_relative "../dummy/config/environment"
require "rails/test_help"

class ReleasesControllerTest < ActionDispatch::IntegrationTest
  CONFIG = {
    "fields" => {
      "title" => { "type" => "string", "required" => true },
      "kind" => { "type" => "enum", "required" => true, "values" => %w[added fixed] },
      "what" => { "type" => "text" },
      "action" => { "type" => "string" },
      "audience" => { "type" => "enum", "values" => %w[public internal] },
      "flag" => { "type" => "string" }
    },
    "surfaces" => {
      "app" => { "title" => "Product updates", "description" => "What changed in the app.", "paths" => [ "app/views/**" ] },
      "api" => { "title" => "API changes", "paths" => [ "openapi.json" ] }
    },
    "versioning" => { "release_id" => "date", "bump" => { "field" => "kind", "levels" => { "added" => "minor", "fixed" => "patch" } } },
    "render" => { "details" => %w[what action] },
    "publication" => { "audience_field" => "audience", "flag_field" => "flag" }
  }.freeze

  setup do
    @root = project_dir
    write_yaml(@root, ".shipnotes.yml", CONFIG)
    release("2026.11.01.1", "1.1.0", [
      { "id" => "search", "title" => "Search your sites", "kind" => "added", "surfaces" => [ "app" ], "audience" => "public",
        "what" => "A search box on every page." },
      { "id" => "ops-dashboard", "title" => "Operator dashboard", "kind" => "added", "surfaces" => [ "app" ], "audience" => "internal" }
    ])
    release("2026.11.20.1", "1.2.0", [
      { "id" => "sites-endpoint", "title" => "List sites over the API", "kind" => "added", "surfaces" => [ "api" ], "audience" => "public",
        "what" => "GET /sites returns your sites.", "action" => "None needed." },
      { "id" => "dark-mode", "title" => "Dark mode", "kind" => "fixed", "surfaces" => [ "app" ], "audience" => "public", "flag" => "dark_mode" }
    ])
    @saved = Shipnotes.configuration.dup
    Shipnotes.configure do |config|
      config.root = @root
      config.cache = false
      config.title = "Changelog"
      config.per_page = 10
      config.flag_enabled = ->(flag) { flag != "dark_mode" }
    end
  end

  teardown do
    %i[root cache title per_page flag_enabled].each { |name| Shipnotes.configuration.public_send("#{name}=", @saved.public_send(name)) }
  end

  test "the index lists public entries, newest release first, grouped by kind" do
    get "/changelog"

    assert_response :success
    body = response.body
    assert_operator body.index("1.2.0"), :<, body.index("1.1.0")
    assert_includes body, "List sites over the API"
    assert_includes body, "A search box on every page."
    assert_select "h3.shipnotes-group__title", "Added"
    assert_select "h3.shipnotes-group__title", "Fixed"
    refute_includes body, "Operator dashboard"
    assert_select "article#change-search h4", /Search your sites/
  end

  test "an entry whose flag is off is marked as coming soon" do
    get "/changelog"

    assert_select "article#change-dark-mode .shipnotes-badge", "Coming soon"
    assert_select "article#change-search .shipnotes-badge", false
  end

  test "detail fields are labelled when more than one is shown" do
    get "/changelog"

    assert_select "article#change-sites-endpoint strong", "What:"
    assert_select "article#change-sites-endpoint strong", "Action:"
  end

  test "a surface page shows only that surface's entries" do
    get "/changelog/api"

    assert_response :success
    assert_includes response.body, "API changes"
    assert_includes response.body, "List sites over the API"
    refute_includes response.body, "Search your sites"
  end

  test "an unknown surface is not found" do
    get "/changelog/nope"

    assert_response :not_found
  end

  test "the JSON format returns releases with entry status" do
    get "/changelog/all.json"

    assert_response :success
    payload = JSON.parse(response.body)
    assert_equal [ "2026.11.20.1", "2026.11.01.1" ], payload["releases"].map { |release| release["release"] }
    assert_equal "1.2.0", payload["releases"].first["version"]
    statuses = payload["releases"].first["entries"].to_h { |entry| [ entry["id"], entry["status"] ] }
    assert_equal({ "sites-endpoint" => "released", "dark-mode" => "pending" }, statuses)
    refute_includes payload["releases"].last["entries"].map { |entry| entry["id"] }, "ops-dashboard"
  end

  test "the Atom feed has one entry per public change with a link to it" do
    get "/changelog/app.atom"

    assert_response :success
    assert_equal "application/atom+xml", response.media_type
    feed = Nokogiri::XML(response.body)
    feed.remove_namespaces!
    assert_equal "Product updates", feed.at("feed > title").text
    assert_equal [ "Dark mode", "Search your sites" ], feed.search("entry > title").map(&:text)
    assert_match %r{/changelog/app\?entry=search#change-search\z}, feed.search("entry link").last["href"]
  end

  test "pages split releases and an entry link opens the page that holds it" do
    Shipnotes.configuration.per_page = 1

    get "/changelog"
    assert_includes response.body, "Page 1 of 2"
    refute_includes response.body, "Search your sites"

    get "/changelog/all", params: { page: "2" }
    assert_includes response.body, "Search your sites"

    get "/changelog/all", params: { entry: "search" }
    assert_includes response.body, "Search your sites"
    assert_includes response.body, "Page 2 of 2"
  end

  test "a page past the end, a malformed page or an unknown entry is not found" do
    Shipnotes.configuration.per_page = 1

    [ { page: "3" }, { page: "0" }, { page: "x" }, { entry: "missing" } ].each do |params|
      get "/changelog/all", params: params
      assert_response :not_found, params.inspect
    end
  end

  test "with caching on, releases are read once until the cache is reset" do
    Shipnotes.configuration.cache = true
    Shipnotes::Engine.reset!
    get "/changelog"
    release("2026.11.25.1", "1.3.0", [ { "id" => "exports", "title" => "Export to CSV", "kind" => "added", "surfaces" => [ "app" ], "audience" => "public" } ])

    get "/changelog"
    refute_includes response.body, "Export to CSV"

    Shipnotes::Engine.reset!
    get "/changelog"
    assert_includes response.body, "Export to CSV"
  ensure
    Shipnotes::Engine.reset!
  end

  test "a project with no releases says so" do
    FileUtils.rm_rf(File.join(@root, "changelog"))

    get "/changelog"

    assert_response :success
    assert_includes response.body, "Nothing has been released yet."
  end

  private

    def release(id, version, entries)
      write_yaml(@root, "changelog/releases/#{id}.yml",
                 { "release" => id, "date" => id.split(".").first(3).join("-"), "version" => version, "entries" => entries })
    end
end
