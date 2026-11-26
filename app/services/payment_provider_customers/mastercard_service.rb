# frozen_string_literal: true

module PaymentProviderCustomers
  class MastercardService < BaseService
    include Customers::PaymentProviderFinder

    Result = BaseResult[:mastercard_customer]

    def initialize(mastercard_customer = nil)
      @mastercard_customer = mastercard_customer
      super(nil)
    end

    def create
      result.mastercard_customer = mastercard_customer
      result
    end

    def update
      result
    end

    def store_token(token:, initial_transaction_id: nil)
      mastercard_customer.token = token
      mastercard_customer.settings["initial_transaction_id"] = initial_transaction_id if initial_transaction_id
      mastercard_customer.save!

      result.mastercard_customer = mastercard_customer
      result
    rescue ActiveRecord::RecordInvalid => e
      result.record_validation_failure!(record: e.record)
    end

    def generate_checkout_url(send_webhook: true)
      result.not_allowed_failure!(code: "feature_not_supported")
    end

    private

    attr_reader :mastercard_customer

    delegate :customer, to: :mastercard_customer
  end
end
