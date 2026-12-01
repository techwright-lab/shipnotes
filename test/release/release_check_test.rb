# frozen_string_literal: true

require_relative "../test_helper"
require "json"
load File.expand_path("../../bin/release-check", __dir__)

class ReleaseCheckTest < Minitest::Test
  include Shipnotes::TestHelpers

  def setup
    @directory = git_project(Shipnotes::Config::FILE => {
      "versioning" => { "release_id" => "version",
                        "files" => [ { "path" => "lib/shipnotes/version.rb", "pattern" => 'VERSION = "(?<version>[^"]+)"' } ] }
    })
    @env = { "GITHUB_REPOSITORY" => "techwright-lab/shipnotes", "GITHUB_EVENT_NAME" => "workflow_run",
             "GITHUB_REF" => "refs/heads/main", "RUNNER_TEMP" => @directory,
             "GITHUB_OUTPUT" => File.join(@directory, "outputs"), "GITHUB_STEP_SUMMARY" => File.join(@directory, "summary") }
    commit_version("0.1.0")
    sync_evidence
    @comparison = "identical"
    @main_version = "0.1.0"
    @tags = []
    @releases = []
    @commands = []
    @gate = ShipnotesRelease.new(env: @env, directory: @directory, command: method(:command))
  end

  def test_verify_reads_the_version_and_writes_notes_from_the_release_file
    assert_equal "Releasing v0.1.0 from #{@main}", @gate.verify!
    outputs = File.read(@env.fetch("GITHUB_OUTPUT"))
    assert_includes outputs, "version=0.1.0"
    assert_includes outputs, "release=true"
    assert_includes outputs, "source_date_epoch=#{git(@directory, 'show', '-s', '--format=%ct', 'HEAD').strip}"
    assert_equal "## Added\n\n- Ship the first version\n", File.read(File.join(@directory, "shipnotes-release-notes.md"))
    %w[ci.yml docs.yml].each do |workflow|
      assert(@commands.any? { |args| args.join.include?("workflows/#{workflow}/runs?head_sha=#{@main}&event=push&branch=main") })
    end
  end

  def test_event_repository_ref_sha_and_version_fail_closed
    { "GITHUB_REPOSITORY" => "another/shipnotes", "GITHUB_EVENT_NAME" => "workflow_dispatch",
      "GITHUB_REF" => "refs/heads/topic", "RELEASE_SHA" => "a" * 40 }.each do |key, value|
      original = @env[key]
      @env[key] = value
      assert_raises(ShipnotesRelease::Refusal, key) { @gate.verify! }
      @env[key] = original
    end
    %w[diverged behind].each do |status|
      @comparison = status
      assert_raises(ShipnotesRelease::Refusal, status) { @gate.verify! }
    end
    @comparison = "ahead"
    @gate.verify!
    %w[0.1.1 0.0.9].each do |later|
      @main_version = later
      assert_raises(ShipnotesRelease::Refusal, later) { @gate.verify! }
    end
  end

  def test_an_unchanged_released_version_skips_without_checking_runs
    @tags = [ { "ref" => "refs/tags/v0.1.0", "object" => { "type" => "commit", "sha" => "d" * 40 } } ]
    @runs = {}
    assert_equal "v0.1.0 is already released from #{'d' * 40}", @gate.verify!
    assert_includes File.read(@env.fetch("GITHUB_OUTPUT")), "release=false"
    assert_includes File.read(@env.fetch("GITHUB_STEP_SUMMARY")), "already released"
    refute(@commands.any? { |args| args.join.include?("/runs?") })
  end

  def test_unfinished_checks_wait_and_the_newest_run_decides
    @runs["docs.yml"] = [ workflow_run("docs.yml").merge("status" => "in_progress", "conclusion" => nil) ]
    assert_equal "Waiting for docs.yml to pass on this commit", @gate.verify!
    assert_includes File.read(@env.fetch("GITHUB_OUTPUT")), "release=false"
    @runs["docs.yml"] << workflow_run("docs.yml").merge("id" => 2)
    assert_match(/\AReleasing/, @gate.verify!)
  end

  def test_each_workflow_must_be_a_successful_push_for_this_repository_and_head
    [ { "conclusion" => "failure" }, { "event" => "pull_request" }, { "head_branch" => "topic" },
      { "head_sha" => "c" * 40 }, { "head_repository" => { "full_name" => "another/shipnotes" } } ].each do |change|
      %w[ci.yml docs.yml].each do |workflow|
        @runs[workflow] = [ workflow_run(workflow).merge(change) ]
        assert_raises(ShipnotesRelease::Refusal, "#{workflow}: #{change}") { @gate.verify! }
        @runs[workflow] = [ workflow_run(workflow) ]
      end
    end
  end

  def test_notes_need_no_github_context_and_a_release_file_for_the_version
    gate = ShipnotesRelease.new(env: {}, directory: @directory, command: method(:command))
    assert_equal "## Added\n\n- Ship the first version\n", gate.notes!
    refute(@commands.any? { |args| args.first == "gh" })

    commit_version("0.2.0", release: false)
    assert_raises(ShipnotesRelease::Refusal) { gate.notes! }
    commit_version("0.2.0-rc.1")
    assert_raises(ShipnotesRelease::Refusal) { gate.notes! }
  end

  def test_a_release_dated_in_the_future_or_without_a_valid_date_is_refused
    [ "2999-01-01", "2026-02-30" ].each do |date|
      commit_version("0.1.0", date: date)
      sync_evidence
      assert_raises(ShipnotesRelease::Refusal, date) { @gate.verify! }
    end
  end

  def test_a_newer_release_tag_or_a_tag_that_is_not_a_commit_is_refused
    @tags = [ { "ref" => "refs/tags/v0.2.0", "object" => { "type" => "commit", "sha" => "d" * 40 } } ]
    assert_raises(ShipnotesRelease::Refusal) { @gate.verify! }
    @tags = [ { "ref" => "refs/tags/v0.1.0", "object" => { "type" => "blob", "sha" => @main } } ]
    assert_raises(ShipnotesRelease::Refusal) { @gate.verify! }
    @tags = [ { "ref" => "refs/tags/v0.1.0", "object" => { "type" => "commit", "sha" => @main } } ]
    assert_match(/\AReleasing/, @gate.verify!)
  end

  def test_artifact_build_is_reproducible_and_existing_bytes_must_match
    write(@directory, "shipnotes.gemspec", <<~SPEC)
      Gem::Specification.new do |spec|
        spec.name = "shipnotes"
        spec.version = "0.1.0"
        spec.authors = ["Example"]
        spec.summary = "An example package"
        spec.files = ["lib/shipnotes/version.rb"]
      end
    SPEC
    @env["RELEASE_VERSION"] = "0.1.0"
    @env["SOURCE_DATE_EPOCH"] = git(@directory, "show", "-s", "--format=%ct", "HEAD").strip
    responses = [ [ 404, "missing" ] ]
    gate = ShipnotesRelease.new(env: @env, directory: @directory, command: method(:command),
                                http: ->(_url) { responses.shift || raise("Unexpected HTTP") })
    gate.artifact!
    assert_includes File.read(@env["GITHUB_OUTPUT"]), "should_publish=true"

    artifact = File.binread(File.join(@directory, "shipnotes-0.1.0.gem"))
    responses.replace([ [ 200, '{"version":"0.1.0","platform":"ruby"}' ], [ 200, artifact ] ])
    gate.artifact!
    assert_includes File.read(@env["GITHUB_OUTPUT"]), "should_publish=false"

    [ [ [ 200, '{"version":"0.1.0","platform":"ruby"}' ], [ 200, "different" ] ],
      [ [ 503, "down" ] ], [ [ 200, "invalid JSON" ] ],
      [ [ 200, '{"version":"0.1.0","platform":"ruby"}' ], [ 404, "missing" ] ] ].each do |sequence|
      responses.replace(sequence)
      assert_raises(ShipnotesRelease::Refusal) { gate.artifact! }
    end
  end

  def test_finish_tags_only_verified_bytes_then_creates_or_repairs_the_github_release
    @env["RELEASE_VERSION"] = "0.1.0"
    write(@directory, "shipnotes-0.1.0.gem", "artifact")
    write(@directory, "shipnotes-release-notes.md", "- Ship the first version\n")
    remote = File.join(project_dir, "remote.git")
    git(@directory, "init", "--bare", "-q", remote)
    git(@directory, "remote", "add", "origin", remote)
    responses = []
    pauses = []
    gate = ShipnotesRelease.new(env: @env, directory: @directory, command: method(:command),
                                http: ->(_url) { responses.shift || raise("Unexpected HTTP") }, sleep: ->(seconds) { pauses << seconds })
    published = [ [ 200, '{"version":"0.1.0","platform":"ruby"}' ], [ 200, "artifact" ] ]

    responses.replace(Array.new(ShipnotesRelease::INDEX_ATTEMPTS) { [ 404, "missing" ] })
    assert_raises(ShipnotesRelease::Refusal) { gate.finish! }
    assert_equal [ ShipnotesRelease::INDEX_INTERVAL ] * (ShipnotesRelease::INDEX_ATTEMPTS - 1), pauses
    assert_empty git(@directory, "tag", "--list")

    pauses.clear
    responses.replace([ [ 404, "indexing" ], *published ])
    gate.finish!
    assert_equal [ ShipnotesRelease::INDEX_INTERVAL ], pauses
    assert_equal @main, git(@directory, "rev-parse", "v0.1.0^{commit}").strip
    assert_includes git(@directory, "ls-remote", "origin", "refs/tags/v0.1.0^{}"), @main
    push = @commands.index { |args| args[0, 3] == [ "git", "push", "origin" ] }
    create = @commands.rindex { |args| args[0, 3] == [ "gh", "release", "create" ] }
    assert_operator push, :<, create
    assert_includes @commands[create], "shipnotes v0.1.0"

    @tags = [ { "ref" => "refs/tags/v0.1.0", "object" => { "type" => "commit", "sha" => "f" * 40 } } ]
    responses.replace(published.dup)
    assert_raises(ShipnotesRelease::Refusal) { gate.finish! }

    @tags = [ { "ref" => "refs/tags/v0.1.0", "object" => { "type" => "commit", "sha" => @main } } ]
    @releases = [ { "tag_name" => "v0.1.0", "body" => "- Ship the first version\n", "name" => "shipnotes v0.1.0",
                    "draft" => false, "prerelease" => false } ]
    @commands.clear
    responses.replace(published.dup)
    gate.finish!
    refute(@commands.any? { |args| args[0, 2] == [ "git", "push" ] || args[0, 2] == [ "gh", "release" ] })

    @releases.first["body"] = "Old notes"
    responses.replace(published.dup)
    gate.finish!
    edit = @commands.find { |args| args[0, 3] == [ "gh", "release", "edit" ] }
    assert_includes edit, "--notes-file"
    assert_includes edit, "--draft=false"
  end

  def test_publish_workflow_gates_credentials_behind_the_checks
    workflow = YAML.load_file(File.expand_path("../../.github/workflows/publish.yml", __dir__))
    run = (workflow["on"] || workflow[true]).fetch("workflow_run")
    assert_equal %w[CI Docs], run.fetch("workflows")
    names = %w[ci.yml docs.yml].map { |file| YAML.load_file(File.expand_path("../../.github/workflows/#{file}", __dir__)).fetch("name") }
    assert_equal run.fetch("workflows"), names
    assert_equal ShipnotesRelease::WORKFLOWS, %w[ci.yml docs.yml]

    check = workflow.fetch("jobs").fetch("check")
    refute check.key?("environment")
    refute check.fetch("permissions").key?("id-token")
    job = workflow.fetch("jobs").fetch("publish")
    assert_equal "release", job.fetch("environment")
    assert_equal "needs.check.outputs.release == 'true'", job.fetch("if")
    steps = job.fetch("steps")
    credentials = steps.index { |step| step.fetch("uses", "").start_with?("rubygems/configure-rubygems-credentials@") }
    %w[verify artifact].each do |mode|
      assert_operator steps.index { |step| step.fetch("run", "").include?("ruby bin/release-check #{mode}") }, :<, credentials
    end
    push = steps.index { |step| step.fetch("run", "").include?("gem push") }
    assert_equal "steps.artifact.outputs.should_publish == 'true'", steps[credentials]["if"]
    assert_equal steps[credentials]["if"], steps[push]["if"]
    assert_operator credentials, :<, push
  end

  def test_ci_requires_release_notes_for_the_version
    ci = YAML.load_file(File.expand_path("../../.github/workflows/ci.yml", __dir__))
    assert(ci.fetch("jobs").fetch("lint").fetch("steps").any? { |step| step["run"] == "ruby bin/release-check notes" })
  end

  private
    def workflow_run(workflow)
      { "id" => 1, "head_sha" => @main, "event" => "push", "head_branch" => "main",
        "head_repository" => { "full_name" => "techwright-lab/shipnotes" }, "path" => ".github/workflows/#{workflow}",
        "status" => "completed", "conclusion" => "success" }
    end

    def sync_evidence
      @env["RELEASE_SHA"] = @main = git(@directory, "rev-parse", "HEAD").strip
      @runs = %w[ci.yml docs.yml].to_h { |workflow| [ workflow, [ workflow_run(workflow) ] ] }
    end

    def commit_version(version, release: true, date: "2026-01-01")
      write(@directory, "lib/shipnotes/version.rb", "module Shipnotes\n  VERSION = \"#{version}\"\nend\n")
      if release
        write_yaml(@directory, "changelog/releases/#{version}.yml",
                   "release" => version, "date" => date, "version" => version,
                   "entries" => [ { "id" => "first", "title" => "Ship the first version", "kind" => "added" } ])
      end
      commit(@directory, "Version #{version}")
    end

    def command(*args)
      @commands << args
      return run_local(*args) unless args.first == "gh"
      return "" if args[0, 2] == [ "gh", "release" ]

      case args.fetch(2)
      when %r{compare/#{@main}\.\.\.main$} then JSON.generate("status" => @comparison)
      when %r{contents/lib/shipnotes/version\.rb\?ref=main$}
        JSON.generate("content" => [ "module Shipnotes\n  VERSION = \"#{@main_version}\"\nend\n" ].pack("m"))
      when %r{workflows/(.+)/runs\?} then JSON.generate([ { "workflow_runs" => @runs.fetch(Regexp.last_match(1)) } ])
      when /matching-refs/ then JSON.generate(@tags)
      when /releases\?/ then JSON.generate([ @releases ])
      else raise "Unexpected command: #{args.inspect}"
      end
    end

    def run_local(*args)
      stdout, stderr, status = Open3.capture3(*args, chdir: @directory)
      raise ShipnotesRelease::Refusal, stderr unless status.success?

      stdout
    end
end
