# frozen_string_literal: true

require "test_helper"

class OpenapiDifferTest < Minitest::Test
  Openapi = Shipnotes::Differs::Openapi

  CANNED = [
    { "id" => "api-path-removed-without-deprecation", "text" => "api path removed without deprecation", "level" => 3,
      "operation" => "GET", "operationId" => "listPets", "path" => "/pets" },
    { "id" => "response-optional-property-removed", "text" => "removed the optional property 'nickname'", "level" => 2,
      "operation" => "GET", "operationId" => "getPet", "path" => "/pets/{id}" },
    { "id" => "api-path-removed-without-deprecation", "text" => "api path removed without deprecation", "level" => 3,
      "operation" => "POST", "operationId" => "reindex", "path" => "/admin/reindex" }
  ].freeze

  def setup
    super
    @saved_env = ENV.to_h.slice("PATH", "OASDIFF")
    ENV.delete("OASDIFF")
    @dir = project_dir
  end

  def teardown
    ENV["PATH"] = @saved_env["PATH"]
    ENV["OASDIFF"] = @saved_env["OASDIFF"]
    super
  end

  def document(internal_operation: nil)
    operation = ->(id) { { "operationId" => id }.merge(id == internal_operation ? { "x-internal" => true } : {}) }
    JSON.generate({ "openapi" => "3.1.0",
                    "paths" => { "/pets" => { "get" => operation.call("listPets") }, "/admin/reindex" => { "post" => operation.call("reindex") } } })
  end

  def fake_oasdiff(output: JSON.generate(CANNED), exit_status: 0, stderr: "", name: "oasdiff")
    write(@dir, "canned.json", output)
    script = write(@dir, "bin/#{name}", <<~SH)
      #!/bin/sh
      printf '%s\\n' "$@" > "#{@dir}/args"
      cp "$2" "#{@dir}/seen-base"
      cp "$3" "#{@dir}/seen-head"
      printf '%s' "#{stderr}" >&2
      cat "#{@dir}/canned.json"
      exit #{exit_status}
    SH
    File.chmod(0o755, script)
    script
  end

  def test_runs_oasdiff_breaking_on_base_and_head_and_maps_its_json
    oasdiff = fake_oasdiff

    findings = Openapi.call("base-doc", "head-doc", { oasdiff: oasdiff })

    assert_equal "breaking\nbase.json\nhead.json\n--format\njson\n", File.read(File.join(@dir, "args"))
    assert_equal "base-doc", File.read(File.join(@dir, "seen-base"))
    assert_equal "head-doc", File.read(File.join(@dir, "seen-head"))
    assert_equal [ [ "GET /pets", true, "api path removed without deprecation" ],
                   [ "GET /pets/{id}", false, "removed the optional property 'nickname'" ],
                   [ "POST /admin/reindex", true, "api path removed without deprecation" ] ],
                 findings.map { |finding| [ finding.subject, finding.breaking, finding.message ] }
  end

  def test_operations_marked_x_internal_in_either_document_are_labelled_internal
    oasdiff = fake_oasdiff

    findings = Openapi.call(document(internal_operation: "reindex"), document, { oasdiff: oasdiff })

    assert_equal [ "POST /admin/reindex" ], findings.select(&:internal).map(&:subject)
  end

  def test_reads_x_internal_from_yaml_documents
    oasdiff = fake_oasdiff
    yaml = YAML.dump(JSON.parse(document(internal_operation: "listPets")))

    findings = Openapi.call(yaml, yaml, { oasdiff: oasdiff })

    assert_equal [ "GET /pets" ], findings.select(&:internal).map(&:subject)
  end

  def test_empty_output_means_no_findings
    assert_empty Openapi.call(document, document, { oasdiff: fake_oasdiff(output: "") })
  end

  def test_a_failing_oasdiff_is_an_error_with_its_stderr
    oasdiff = fake_oasdiff(output: "", exit_status: 1, stderr: "failed to load base.json")

    error = assert_raises(Shipnotes::Error) { Openapi.call(document, document, { oasdiff: oasdiff }) }
    assert_equal "oasdiff failed: failed to load base.json", error.message
    refute_kind_of Shipnotes::Differs::Skipped, error
  end

  # A wrong --oasdiff or OASDIFF path must reach the user as a Shipnotes::Error
  # (which the CLI prints), not as an uncaught Errno backtrace.
  def test_an_oasdiff_path_that_does_not_exist_is_a_clear_error
    missing = File.join(@dir, "no-such-oasdiff")

    error = assert_raises(Shipnotes::Error) { Openapi.call(document, document, { oasdiff: missing }) }
    assert_includes error.message, missing
  end

  def test_uses_the_oasdiff_environment_variable
    ENV["OASDIFF"] = fake_oasdiff(name: "oasdiff-custom")

    assert_equal 3, Openapi.call(document, document).size
  end

  def test_option_wins_over_the_environment_variable
    ENV["OASDIFF"] = File.join(@dir, "does-not-exist")

    assert_equal 3, Openapi.call(document, document, { oasdiff: fake_oasdiff }).size
  end

  def test_finds_oasdiff_on_the_path
    fake_oasdiff
    ENV["PATH"] = [ File.join(@dir, "bin"), @saved_env["PATH"] ].join(File::PATH_SEPARATOR)

    assert_equal 3, Openapi.call(document, document).size
  end

  def test_skipped_when_oasdiff_cannot_be_found
    ENV["PATH"] = project_dir

    error = assert_raises(Shipnotes::Differs::Skipped) { Openapi.call(document, document) }
    assert_equal "oasdiff not found (install it, set OASDIFF or pass --oasdiff)", error.message
  end
end
