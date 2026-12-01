# frozen_string_literal: true

module Shipnotes
  class GitDiff
    Error = Class.new(Shipnotes::Error)
    Change = Data.define(:status, :path)

    attr_reader :root, :base

    def initialize(root, base_ref)
      @root = File.expand_path(root.to_s)
      @base = git("merge-base", base_ref, "HEAD").strip
    end

    def changes
      @changes ||= git("diff", "--name-status", "--no-renames", base, "HEAD").lines.map do |line|
        status, path = line.chomp.split("\t", 2)
        Change.new(status: status[0], path: path)
      end
    end

    def base_source = Source::GitRevision.new(root, base)
    def head_source = Source::GitRevision.new(root, "HEAD")

    # Added and removed lines per file, without the diff's own +++/--- headers.
    def changed_lines
      @changed_lines ||= begin
        lines = Hash.new { |hash, key| hash[key] = [] }
        current = old_path = nil
        header = false
        git("diff", "--unified=0", "--no-renames", "--no-color", base, "HEAD").each_line do |line|
          if line.start_with?("diff --git ")
            header = true
            current = nil
          elsif header && line.start_with?("--- ")
            old_path = diff_path(line)
          elsif header && line.start_with?("+++ ")
            new_path = diff_path(line)
            current = new_path == "/dev/null" ? old_path : new_path
          elsif line.start_with?("@@")
            header = false
          elsif current && !header && line.match?(/\A[+-]/)
            lines[current] << line.chomp
          end
        end
        lines
      end
    end

    def uncommitted(directory)
      git("status", "--porcelain", "--untracked-files=all", "--", "#{directory}/").lines.map { |line| line.chomp[3..] }
    end

    private

      def diff_path(line) = line.chomp[4..].sub(%r{\A[ab]/}, "")

      def git(*args)
        output, error, status = Open3.capture3("git", *args, chdir: root)
        raise Error, "git #{args.join(' ')} failed: #{error.strip}" unless status.success?

        output
      end
  end
end
