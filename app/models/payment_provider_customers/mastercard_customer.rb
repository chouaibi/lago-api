# frozen_string_literal: true

module PaymentProviderCustomers
  class MastercardCustomer < BaseCustomer
    settings_accessors :mastercard_token

    def require_provider_payment_id?
      false
    end

    def token
      mastercard_token
    end

    def token=(value)
      self.mastercard_token = value
    end
  end
end
