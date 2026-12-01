# frozen_string_literal: true

module Shipnotes
  class ReleasesController < Shipnotes.configuration.parent_controller.constantize
    PAGE = /\A[1-9]\d{0,8}\z/

    layout -> { Shipnotes.configuration.layout }
    helper Shipnotes::ReleasesHelper
    helper_method :shipnotes_settings, :shipnotes_config, :shipnotes_publication

    def index
      @surface = params[:surface] && shipnotes_config.surface(params[:surface])
      return head(:not_found) if params[:surface] && @surface.nil?

      releases = shipnotes_publication.releases(surface: @surface&.key)
      @page = selected_page(releases)
      @total_pages = [ (releases.size.to_f / per_page).ceil, 1 ].max
      return head(:not_found) if @page.nil? || @page > @total_pages

      @releases = releases.slice((@page - 1) * per_page, per_page) || []
      respond_to do |format|
        format.html
        format.atom
        format.json { render json: json_payload }
      end
    end

    private

      def shipnotes_settings = Shipnotes.configuration
      def shipnotes_config = @shipnotes_config ||= Shipnotes::Engine.project_config
      def shipnotes_publication = @shipnotes_publication ||= Shipnotes::Engine.publication(shipnotes_config)
      def per_page = [ shipnotes_settings.per_page.to_i, 1 ].max

      # ?entry=<id> opens the page that holds that entry, so a shared link
      # keeps working after newer releases push it off the first page.
      def selected_page(releases)
        if params[:entry].is_a?(String)
          index = releases.index { |release| release.includes_entry?(params[:entry]) }
          return index && index / per_page + 1
        end

        value = params.fetch(:page, "1")
        value.is_a?(String) && value.match?(PAGE) ? value.to_i : nil
      end

      def json_payload
        {
          title: @surface&.title || shipnotes_settings.title,
          surface: @surface&.key,
          page: @page,
          total_pages: @total_pages,
          releases: @releases.map do |release|
            release.to_h.except("entries").merge(
              "entries" => release.entries.map { |entry| entry.to_h.merge("status" => shipnotes_publication.status(entry)) }
            )
          end
        }
      end
  end
end
