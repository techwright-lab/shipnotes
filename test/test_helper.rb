# frozen_string_literal: true

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "shipnotes"
require "minitest/autorun"
require "stringio"
require "tmpdir"

module Shipnotes
  module TestHelpers
    def teardown
      Array(@tmp_dirs).each { |dir| FileUtils.rm_rf(dir) }
      super
    end

    # A fresh project directory, removed after the test.
    def project_dir
      dir = Dir.mktmpdir("shipnotes-test")
      (@tmp_dirs ||= []) << dir
      dir
    end

    def write(root, path, content)
      full = File.join(root, path)
      FileUtils.mkdir_p(File.dirname(full))
      File.write(full, content)
      full
    end

    def write_yaml(root, path, data) = write(root, path, YAML.dump(data))

    def config_for(root, data = {})
      write_yaml(root, Config::FILE, data) unless data.empty?
      Config.load(root)
    end

    def entry(id, **data) = Entry.new(id: id, data: data.transform_keys(&:to_s))

    # A git repository with an initial commit on main.
    def git_project(files = {})
      root = project_dir
      git(root, "init", "-q", "-b", "main")
      git(root, "config", "user.email", "test@example.com")
      git(root, "config", "user.name", "Test")
      git(root, "config", "commit.gpgsign", "false")
      files.each { |path, content| content.is_a?(Hash) ? write_yaml(root, path, content) : write(root, path, content) }
      commit(root, "initial")
      root
    end

    def git(root, *args)
      output, error, status = Open3.capture3("git", *args, chdir: root)
      raise "git #{args.join(' ')} failed: #{error}" unless status.success?

      output
    end

    def commit(root, message)
      git(root, "add", "-A")
      git(root, "commit", "-q", "--allow-empty", "-m", message)
    end

    def branch(root, name) = git(root, "checkout", "-q", "-b", name)

    # Runs the CLI in-process and returns [exit status, stdout, stderr].
    def run_cli(root, *argv, input: "", env: {})
      out = StringIO.new
      err = StringIO.new
      status = Cli.start(argv, out: out, err: err, input: StringIO.new(input), env: env, cwd: root)
      [ status, out.string, err.string ]
    end
  end
end

Minitest::Test.include(Shipnotes::TestHelpers)
