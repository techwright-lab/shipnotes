# frozen_string_literal: true

module Shipnotes
  # Reads the current pull request's labels through the GitHub CLI. In GitHub
  # Actions it uses PR_NUMBER (or the event's number) and GITHUB_REPOSITORY.
  class GitHubLabels
    def initialize(root, env: ENV, runner: Open3.method(:capture3))
      @root = root
      @env = env
      @runner = runner
    end

    # nil when the labels cannot be read: no gh, no PR, or no access.
    def labels
      args = [ "gh", "pr", "view" ]
      number = @env["PR_NUMBER"].to_s[/\A\d+\z/]
      args << number if number
      args.push("--repo", @env["GITHUB_REPOSITORY"]) if number && @env["GITHUB_REPOSITORY"]
      args.push("--json", "labels", "--jq", ".labels[].name")
      output, _error, status = @runner.call(*args, chdir: @root)
      status.success? ? output.lines.map(&:strip).reject(&:empty?) : nil
    rescue SystemCallError
      nil
    end

    def include?(name) = Array(labels).include?(name)
  end
end
