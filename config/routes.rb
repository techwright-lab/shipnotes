# frozen_string_literal: true

Shipnotes::Engine.routes.draw do
  root to: "releases#index"
  get "all(.:format)", to: "releases#index", as: :all_releases
  get ":surface(.:format)", to: "releases#index", as: :surface_releases, constraints: { surface: /[a-z0-9][a-z0-9_-]*/ }
end
