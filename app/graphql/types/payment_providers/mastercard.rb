# frozen_string_literal: true

module Types
  module PaymentProviders
    class Mastercard < Types::BaseObject
      graphql_name "MastercardProvider"

      field :id,                   ID,                   null: false
      field :code,                 String,               null: false
      field :name,                 String,               null: false
      field :merchant_id,          ObfuscatedStringType, null: true, permission: "organization:integrations:view"
      field :api_password,         ObfuscatedStringType, null: true, permission: "organization:integrations:view"
      field :success_redirect_url, String,               null: true, permission: "organization:integrations:view"
      field :webhook_secret,       String,               null: true, permission: "organization:integrations:view"
    end
  end
end
