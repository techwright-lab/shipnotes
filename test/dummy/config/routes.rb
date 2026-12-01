# frozen_string_literal: true

Rails.application.routes.draw do
  mount Shipnotes::Engine, at: "/changelog"
end
