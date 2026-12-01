# frozen_string_literal: true

module Shipnotes
  # Where changelog files are read from: the working tree, or one git revision
  # so the PR check can read the base and head side by side.
  module Source
    class Filesystem
      attr_reader :root

      def initialize(root)
        @root = File.expand_path(root.to_s)
      end

      def list(directory)
        base = File.join(root, directory)
        Dir.glob(File.join(base, "**", "*"), File::FNM_DOTMATCH)
          .reject { |path| File.directory?(path) }
          .map { |path| path.delete_prefix("#{root}/") }
          .sort
      end

      def read(path)
        full = File.join(root, path)
        File.file?(full) ? File.read(full) : nil
      end
    end

    class GitRevision
      attr_reader :root, :revision

      def initialize(root, revision)
        @root = File.expand_path(root.to_s)
        @revision = revision
      end

      def list(directory)
        output, _error, status = Open3.capture3("git", "ls-tree", "-r", "--name-only", revision, "--", "#{directory}/", chdir: root)
        status.success? ? output.lines.map(&:chomp).sort : []
      end

      def read(path)
        output, _error, status = Open3.capture3("git", "show", "#{revision}:#{path}", chdir: root)
        status.success? ? output : nil
      end
    end
  end
end
