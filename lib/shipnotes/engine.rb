# frozen_string_literal: true

require "shipnotes"

module Shipnotes
  class Engine < ::Rails::Engine
    isolate_namespace Shipnotes

    class << self
      # The project's .shipnotes.yml, read once when caching is on (the
      # default wherever the app eager-loads, so production reads it once).
      def project_config
        settings = Shipnotes.configuration
        return load_project_config(settings) unless cache?(settings)

        @project_config_mutex.synchronize { @project_config ||= load_project_config(settings) }
      end

      def publication(config = project_config)
        settings = Shipnotes.configuration
        return Publication.new(config, flag_enabled: settings.flag_enabled) unless cache?(settings)

        @project_config_mutex.synchronize do
          @repository ||= Repository.new(config).tap { |repository| repository.releases && repository.entries }
        end
        Publication.new(config, repository: @repository, flag_enabled: settings.flag_enabled)
      end

      def reset!
        @project_config_mutex.synchronize { @project_config = @repository = nil }
      end

      private

        def cache?(settings) = settings.cache.nil? ? ::Rails.application.config.eager_load : settings.cache

        def load_project_config(settings)
          Config.load(settings.root || ::Rails.root, path: settings.config_path)
        end
    end

    @project_config_mutex = Mutex.new
  end
end
