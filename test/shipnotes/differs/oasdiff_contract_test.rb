# frozen_string_literal: true

require "test_helper"

# Runs the openapi differ against a real oasdiff binary, so a change in
# oasdiff's JSON output fails here. CI's oasdiff job sets OASDIFF.
class OasdiffContractTest < Minitest::Test
  def setup
    super
    skip "set OASDIFF to an oasdiff binary to run this test" unless ENV["OASDIFF"]
  end

  def document(paths)
    operations = {
      "/pets" => { "get" => operation("listPets") },
      "/pets/{id}" => { "get" => operation("getPet").merge("parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "string" } } ]) },
      "/admin/reindex" => { "post" => operation("reindex").merge("x-internal" => true) }
    }
    JSON.generate({ "openapi" => "3.0.3", "info" => { "title" => "Pets", "version" => "1.0.0" }, "paths" => operations.slice(*paths) })
  end

  def operation(id) = { "operationId" => id, "responses" => { "200" => { "description" => "OK" } } }

  def findings(base_paths, head_paths)
    Shipnotes::Differs::Openapi.call(document(base_paths), document(head_paths))
  end

  def test_a_removed_operation_is_breaking
    result = findings([ "/pets", "/pets/{id}" ], [ "/pets/{id}" ])

    removed = result.find { |finding| finding.subject == "GET /pets" }
    assert removed, "expected a finding for GET /pets, got #{result.map(&:subject)}"
    assert removed.breaking
    refute removed.internal
  end

  def test_an_added_operation_is_not_breaking
    assert_empty findings([ "/pets" ], [ "/pets", "/pets/{id}" ]).select(&:breaking)
  end

  def test_a_removed_x_internal_operation_is_labelled_internal
    result = findings([ "/pets", "/admin/reindex" ], [ "/pets" ])

    assert_equal [ [ "POST /admin/reindex", true ] ], result.map { |finding| [ finding.subject, finding.internal ] }
  end
end
