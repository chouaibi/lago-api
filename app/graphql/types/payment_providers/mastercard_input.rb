# frozen_string_literal: true

module Types
  module PaymentProviders
    class MastercardInput < BaseInputObject
      description "Mastercard input arguments"

      argument :api_password, String, required: true
      argument :code, String, required: true
      argument :merchant_id, String, required: true
      argument :name, String, required: true
      argument :success_redirect_url, String, required: false
    end
  end
end
