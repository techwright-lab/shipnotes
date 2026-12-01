# frozen_string_literal: true

module Shipnotes
  # Settings for the Rails engine. Set them in an initializer with
  # `Shipnotes.configure { |config| ... }`.
  class EngineConfiguration
    attr_accessor :root, :config_path, :title, :description, :per_page, :layout, :parent_controller, :flag_enabled, :cache

    def initialize
      @root = nil
      @config_path = nil
      @title = "Changelog"
      @description = nil
      @per_page = 10
      @layout = "shipnotes/application"
      @parent_controller = "ActionController::Base"
      @flag_enabled = nil
      @cache = nil
    end
  end
end
