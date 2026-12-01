# frozen_string_literal: true

require "optparse"

module Shipnotes
  class Cli
    COMMANDS = {
      "init" => "Write .shipnotes.yml and the entry folders",
      "new" => "Add an unreleased entry",
      "status" => "Show unreleased entries and the next version",
      "lint" => "Validate every entry and release file",
      "check" => "Check a branch against its base (for CI)",
      "release" => "Move unreleased entries into a release and bump versions",
      "render" => "Write the changelog file from the releases",
      "notes" => "Print one release as Markdown (for a GitHub release)",
      "current" => "Print the current version",
      "next" => "Print the version the unreleased entries lead to"
    }.freeze

    def self.start(argv, out: $stdout, err: $stderr, input: $stdin, env: ENV, cwd: Dir.pwd)
      new(argv, out: out, err: err, input: input, env: env, cwd: cwd).run
    end

    def initialize(argv, out:, err:, input:, env:, cwd:)
      @argv = argv.dup
      @out = out
      @err = err
      @input = input
      @env = env
      @cwd = cwd
      @root = nil
    end

    def run
      command = @argv.shift
      case command
      when nil, "help", "-h", "--help" then help
      when "-v", "--version", "version" then @out.puts(VERSION) || 0
      when *COMMANDS.keys then send("run_#{command}")
      else usage_error("unknown command #{command.inspect}")
      end
    rescue OptionParser::ParseError => error
      usage_error(error.message)
    rescue Shipnotes::Error => error
      @err.puts("shipnotes: #{error.message}")
      1
    end

    private

      def help
        @out.puts("Usage: shipnotes COMMAND [options]  (shipnotes COMMAND --help for its options)\n\nCommands:")
        COMMANDS.each { |name, summary| @out.puts(format("  %-9s %s", name, summary)) }
        0
      end

      def usage_error(message)
        @err.puts("shipnotes: #{message}")
        @err.puts("Run `shipnotes help` for usage.")
        2
      end

      def parse(banner)
        parser = OptionParser.new
        parser.banner = "Usage: shipnotes #{banner}"
        parser.on("--root DIR", "Project root (default: the nearest folder with #{Config::FILE})") { |dir| @root = File.expand_path(dir, @cwd) }
        yield parser if block_given?
        parser.on("-h", "--help", "Show this help") do
          @out.puts(parser)
          throw :help
        end
        parser.parse!(@argv)
      end

      def with_help
        catch(:help) { return yield }
        0
      end

      def config = @config ||= Config.load(root)

      def root
        @root ||= begin
          dir = @cwd
          dir = File.dirname(dir) until File.exist?(File.join(dir, Config::FILE)) || File.dirname(dir) == dir
          File.exist?(File.join(dir, Config::FILE)) ? dir : git_root || @cwd
        end
      end

      def git_root
        output, _error, status = Open3.capture3("git", "rev-parse", "--show-toplevel", chdir: @cwd)
        status.success? ? output.strip : nil
      rescue SystemCallError
        nil
      end

      def no_arguments!
        raise OptionParser::NeedlessArgument, @argv.join(" ") if @argv.any?
      end

      def run_init
        rails = false
        version_file = nil
        with_help do
          parse("init [--rails] [--version-file PATH]") do |parser|
            parser.on("--rails", "Add an app surface for Rails views and routes") { rails = true }
            parser.on("--version-file PATH", "A Ruby file with VERSION = \"x.y.z\" to bump on release") { |path| version_file = path }
          end
          no_arguments!
          @root ||= @cwd
          Init.new(root, rails: rails, version_file: version_file).call.each { |path| @out.puts("created #{path}") }
          0
        end
      end

      def run_new
        values = {}
        slug = nil
        with_help do
          parse("new [--FIELD VALUE ...] [--slug SLUG]") do |parser|
            # Field flags come from the config, so the config is read first.
            root_index = @argv.index("--root")
            root_value = root_index ? @argv[root_index + 1] : @argv.find { |arg| arg.start_with?("--root=") }&.delete_prefix("--root=")
            @root = File.expand_path(root_value, @cwd) if root_value
            config.fields.each_value do |field|
              flag = "--#{field.name.tr('_', '-')} VALUE"
              parser.on(flag, field.description || "Set #{field.name}") { |value| values[field.name] = value }
            end
            parser.on("--field NAME=VALUE", "Set any field") do |pair|
              name, value = pair.split("=", 2)
              raise OptionParser::InvalidArgument, pair unless value

              values[name] = value
            end
            parser.on("--slug SLUG", "File name for the entry (default: from the title)") { |value| slug = value }
          end
          no_arguments!
          path = EntryWriter.new(config, input: @input, output: @out).call(values: values, slug: slug)
          @out.puts("created #{path}")
          0
        end
      end

      def run_status
        with_help do
          parse("status")
          no_arguments!
          repository = Repository.new(config)
          entries = repository.entries
          current = current_version(repository)
          @out.puts("current version: #{current}") if current
          if entries.empty?
            @out.puts("no unreleased entries")
          else
            @out.puts("unreleased entries (#{entries.size}):")
            bump = VersionBump.new(config.versioning)
            entries.each do |entry|
              level = config.versioning.semver? ? " [#{bump.level_for(entry) || 'none'}]" : ""
              @out.puts("  #{entry.id}#{level}: #{entry.title}")
            end
            @out.puts("next version: #{next_version(repository) || current}") if config.versioning.semver?
          end
          problems = repository.problems
          @out.puts("#{problems.size} problem(s); run `shipnotes lint`") if problems.any?
          0
        end
      end

      def run_lint
        with_help do
          parse("lint")
          no_arguments!
          problems = Repository.new(config).problems
          problems.each { |problem| @err.puts("✗ #{problem}") }
          next 1 if problems.any?

          @out.puts("✓ changelog entries are valid")
          0
        end
      end

      def run_check
        entry_required = true
        oasdiff = nil
        skip_label = nil
        with_help do
          parse("check BASE_REF [--skip-entry] [--skip-label NAME] [--oasdiff PATH]") do |parser|
            parser.on("--skip-entry", "--no-entry-required", "Do not require an entry (other checks still run)") { entry_required = false }
            parser.on("--skip-label NAME", "Skip the entry rule when the PR has this label (reads labels with gh)") { |name| skip_label = name }
            parser.on("--oasdiff PATH", "oasdiff binary for OpenAPI contracts") { |path| oasdiff = path }
          end
          base = @argv.shift
          raise OptionParser::MissingArgument, "BASE_REF" unless base

          no_arguments!
          if entry_required && skip_label && GitHubLabels.new(root, env: @env).include?(skip_label)
            @out.puts("  the #{skip_label} label is set")
            entry_required = false
          end
          result = Check.new(config, base: base, entry_required: entry_required, oasdiff: oasdiff).call
          result.notes.each { |note| @out.puts("  #{note}") }
          result.errors.each { |error| @err.puts("✗ #{error}") }
          next 1 unless result.passed?

          @out.puts("✓ shipnotes check passed against #{base}")
          0
        end
      end

      def run_release
        version = nil
        date = nil
        dry_run = false
        with_help do
          parse("release [--version X.Y.Z] [--date YYYY-MM-DD] [--dry-run]") do |parser|
            parser.on("--version VERSION", "Use this version instead of the computed one (pre-releases too)") { |value| version = value }
            parser.on("--date DATE", "Release date (default: today)") { |value| date = value }
            parser.on("--dry-run", "Show what would change without writing") { dry_run = true }
          end
          no_arguments!
          result = Releaser.new(config).call(version: version, date: date, dry_run: dry_run)
          unless result
            @out.puts("no unreleased entries; nothing to release")
            next 0
          end

          prefix = dry_run ? "would release" : "released"
          change = result.version && result.version != result.previous_version ? " (#{result.previous_version} -> #{result.version})" : ""
          @out.puts("#{prefix} #{result.id}#{change} with #{result.entries.join(', ')}")
          result.written.each { |path| @out.puts("  #{dry_run ? 'would write' : 'wrote'} #{path}") }
          result.deleted.each { |path| @out.puts("  #{dry_run ? 'would delete' : 'deleted'} #{path}") }
          0
        end
      end

      def run_render
        output = nil
        unreleased = false
        with_help do
          parse("render [--output PATH|-] [--unreleased]") do |parser|
            parser.on("--output PATH", "Write here instead of render.output; - prints it") { |path| output = path }
            parser.on("--unreleased", "Include an Unreleased section") { unreleased = true }
          end
          no_arguments!
          renderer = Renderer.new(config)
          if output == "-" || (output.nil? && config.render.output.nil?)
            @out.print(renderer.changelog(unreleased: unreleased))
          else
            target = output || config.render.output
            path = File.join(root, target)
            FileUtils.mkdir_p(File.dirname(path))
            File.write(path, renderer.changelog(unreleased: unreleased))
            @out.puts("wrote #{target}")
          end
          0
        end
      end

      def run_notes
        with_help do
          parse("notes [RELEASE_ID|VERSION]")
          wanted = @argv.shift
          no_arguments!
          releases = Repository.new(config).releases
          release = wanted ? releases.find { |item| item.id == wanted || item.version == wanted.delete_prefix("v") } : releases.last
          raise Error, wanted ? "no release #{wanted}" : "no releases yet" unless release

          @out.print(Renderer.new(config).notes(release))
          0
        end
      end

      def run_current
        with_help do
          parse("current")
          no_arguments!
          raise Error, "this project does not version releases" unless config.versioning.semver?

          @out.puts(current_version(Repository.new(config)))
          0
        end
      end

      def run_next
        with_help do
          parse("next")
          no_arguments!
          raise Error, "this project does not version releases" unless config.versioning.semver?

          repository = Repository.new(config)
          @out.puts(next_version(repository) || current_version(repository))
          0
        end
      end

      def current_version(repository)
        return nil unless config.versioning.semver?

        versions = VersionTargets.new(config).read do |path|
          full = File.join(root, path)
          File.file?(full) ? File.read(full) : nil
        end
        Releaser.current_version(config, repository, versions)
      end

      def next_version(repository)
        return nil if repository.entries.empty?

        VersionBump.new(config.versioning).next_version(current_version(repository), repository.entries)
      end
  end
end
