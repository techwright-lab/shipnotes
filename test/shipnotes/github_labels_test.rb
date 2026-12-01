# frozen_string_literal: true

require "test_helper"

class GitHubLabelsTest < Minitest::Test
  Status = Data.define(:ok) do
    def success? = ok
  end

  JQ = [ "--json", "labels", "--jq", ".labels[].name" ].freeze

  def labels(env: {}, output: "", ok: true, &runner)
    @calls = []
    runner ||= lambda do |*args, **options|
      @calls << [ args, options ]
      [ output, "", Status.new(ok) ]
    end
    Shipnotes::GitHubLabels.new("/repo", env: env, runner: runner)
  end

  def test_reads_label_names_for_the_current_branch
    reader = labels(output: "no-changelog\n\n  breaking  \n")

    assert_equal %w[no-changelog breaking], reader.labels
    assert_equal [ [ [ "gh", "pr", "view", *JQ ], { chdir: "/repo" } ] ], @calls
  end

  def test_uses_the_pr_number_and_repository_in_actions
    reader = labels(env: { "PR_NUMBER" => "42", "GITHUB_REPOSITORY" => "acme/app" }, output: "no-changelog\n")

    assert_equal [ "no-changelog" ], reader.labels
    assert_equal [ "gh", "pr", "view", "42", "--repo", "acme/app", *JQ ], @calls.first.first
  end

  def test_ignores_a_pr_number_that_is_not_a_number
    reader = labels(env: { "PR_NUMBER" => "42; rm -rf /" })
    reader.labels

    assert_equal [ "gh", "pr", "view", *JQ ], @calls.first.first
  end

  # gh refuses `pr view --repo` without a PR number, so an empty PR_NUMBER (a
  # push event) must fall back to the current branch rather than pass --repo.
  def test_passes_the_repository_only_with_a_pr_number
    reader = labels(env: { "PR_NUMBER" => "", "GITHUB_REPOSITORY" => "acme/app" })
    reader.labels

    assert_equal [ "gh", "pr", "view", *JQ ], @calls.first.first
  end

  def test_nil_when_gh_fails
    assert_nil labels(output: "no-changelog\n", ok: false).labels
  end

  def test_nil_when_gh_is_not_installed
    reader = labels { |*| raise Errno::ENOENT, "gh" }

    assert_nil reader.labels
    refute reader.include?("no-changelog")
  end

  def test_include_checks_for_an_exact_label
    reader = labels(output: "no-changelog\nbreaking-change\n")

    assert reader.include?("no-changelog")
    refute reader.include?("breaking")
  end
end
