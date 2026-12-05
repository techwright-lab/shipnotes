# frozen_string_literal: true

module Shipnotes
  module ReleasesHelper
    def shipnotes_groups(entries) = shipnotes_view.groups(entries)

    # Pairs of [label, text]; the label is nil when only one detail field is shown.
    def shipnotes_details(entry)
      names = shipnotes_config.render.details
      names.filter_map do |name|
        text = entry[name].to_s
        next if text.strip.empty?

        [ names.size > 1 ? name.tr("_", " ").capitalize : nil, text ]
      end
    end

    def shipnotes_release_title(release) = release.version || release.id

    def shipnotes_date(release, format: "%B %-d, %Y") = Date.iso8601(release.date).strftime(format)

    def shipnotes_page_path(page)
      query = page > 1 ? { page: page } : {}
      @surface ? surface_releases_path(@surface.key, query) : (page > 1 ? all_releases_path(query) : root_path)
    end

    def shipnotes_feed_url
      @surface ? surface_releases_url(@surface.key, format: :atom) : all_releases_url(format: :atom)
    end

    def shipnotes_entry_url(entry)
      base = @surface ? surface_releases_url(@surface.key, entry: entry.id) : all_releases_url(entry: entry.id)
      "#{base}#change-#{entry.id}"
    end

    private

      def shipnotes_view = @shipnotes_view ||= Shipnotes::Renderer::View.new(config: shipnotes_config)
  end
end
