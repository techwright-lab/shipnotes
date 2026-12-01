# frozen_string_literal: true

module Shipnotes
  # Writes a starter .shipnotes.yml and the entry folders.
  class Init
    RAILS_SURFACES = <<~YAML
      surfaces:
        app:
          title: App
          description: Pages, routes and anything a signed-in user sees.
          paths:
            - app/views/**
            - app/javascript/**
            - config/routes.rb
            - config/routes/**
          exclude:
            - app/views/admin/**
    YAML

    def initialize(root, rails: false, version_file: nil)
      @root = File.expand_path(root.to_s)
      @rails = rails
      @version_file = version_file
    end

    def call
      path = File.join(@root, Config::FILE)
      raise Error, "#{Config::FILE} already exists" if File.exist?(path)

      File.write(path, template)
      config = Config.load(@root)
      [ config.unreleased_dir, config.releases_dir ].each do |directory|
        FileUtils.mkdir_p(File.join(@root, directory))
        keep = File.join(@root, directory, ".keep")
        File.write(keep, "") unless File.exist?(keep)
      end
      [ Config::FILE, "#{config.unreleased_dir}/", "#{config.releases_dir}/" ]
    end

    private

      def template
        <<~YAML
          # Shipnotes configuration. Every key is optional; see the README for the full list.
          directory: changelog

          fields:
            title: { type: string, required: true, description: One line that names the change }
            kind: { type: enum, required: true, values: [added, changed, deprecated, removed, fixed, security] }
            body: { type: text, description: Details for the reader }

          #{@rails ? RAILS_SURFACES : "surfaces: {}\n"}
          versioning:
            scheme: semver
            release_id: #{@rails && !@version_file ? 'date' : 'version'}
            files:#{version_files}

          render:
            output: CHANGELOG.md
        YAML
      end

      def version_files
        return " []" unless @version_file

        "\n    - path: #{@version_file}\n      pattern: 'VERSION = \"(?<version>[^\"]+)\"'"
      end
  end
end
