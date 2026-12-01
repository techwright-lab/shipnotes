# frozen_string_literal: true

module Shipnotes
  class Renderer
    TEMPLATES = File.expand_path("templates", __dir__)

    # The binding every template renders against; its public methods are the
    # helpers a custom template can call.
    class View
      attr_reader :config, :title, :releases, :unreleased, :release

      def initialize(config:, title: nil, releases: [], unreleased: [], release: nil)
        @config = config
        @title = title
        @releases = releases
        @unreleased = unreleased
        @release = release
      end

      def release_heading(release)
        label = release.version && release.version != release.id ? " (#{release.version})" : ""
        "[#{release.id}] - #{release.date}#{label}"
      end

      def groups(entries)
        field = config.render.group_by && config.field(config.render.group_by)
        return [ [ nil, entries ] ] unless field

        grouped = entries.group_by { |entry| entry[field.name].to_s }
        order = field.values.any? ? field.values : grouped.keys.sort
        (order & grouped.keys).map { |value| [ heading(value), grouped[value] ] } +
          (grouped.keys - order).sort.map { |value| [ heading(value), grouped[value] ] }
      end

      def heading(value)
        config.render.headings.fetch(value.to_s) { value.to_s.tr("_-", "  ").capitalize }
      end

      def section(entries, level: 3)
        groups(entries).map do |name, items|
          head = name ? "\n#{'#' * level} #{name}\n" : ""
          "#{head}\n#{items.map { |entry| entry_markdown(entry) }.join("\n")}\n"
        end.join
      end

      def entry_markdown(entry)
        details = config.render.details.filter_map { |name| entry[name] }.map(&:to_s).reject { |text| text.strip.empty? }
        lines = [ "- #{entry.title}" ]
        details.each { |text| lines << "" << text.strip.gsub(/^(?=.)/, "  ") }
        "#{lines.join("\n")}\n"
      end

      def render(template) = ERB.new(template, trim_mode: "-").result(binding).gsub(/\n{3,}/, "\n\n")
    end

    def initialize(config, repository = Repository.new(config))
      @config = config
      @repository = repository
      @publication = Publication.new(config, repository: repository)
    end

    def changelog(unreleased: false)
      entries = unreleased ? @publication.public_entries(@repository.entries) : []
      View.new(config: @config, title: @config.render.title, releases: @publication.releases, unreleased: entries)
          .render(template(@config.render.template, "changelog.md.erb"))
    end

    def notes(release)
      public_release = release.with(entries: @publication.public_entries(release.entries))
      View.new(config: @config, release: public_release).render(template(nil, "release_notes.md.erb")).sub(/\A\n+/, "").sub(/\n+\z/, "\n")
    end

    def write(unreleased: false)
      output = @config.render.output
      return nil unless output

      path = File.join(@config.root, output)
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, changelog(unreleased: unreleased))
      output
    end

    private

      def template(custom, default)
        path = custom ? File.join(@config.root, custom) : File.join(TEMPLATES, default)
        raise Error, "render template #{custom} does not exist" unless File.file?(path)

        File.read(path)
      end
  end
end
