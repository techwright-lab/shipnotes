# frozen_string_literal: true

require "rails"
require "action_controller/railtie"
require "action_view/railtie"
require "shipnotes/engine"

module Dummy
  class Application < Rails::Application
    config.root = File.expand_path("..", __dir__)
    config.load_defaults Rails::VERSION::STRING.to_f
    config.eager_load = false
    config.secret_key_base = "test"
    config.hosts.clear
    config.logger = Logger.new(nil)
    config.active_support.deprecation = :stderr
  end
end
