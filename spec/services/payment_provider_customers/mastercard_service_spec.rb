# frozen_string_literal: true

require "rails_helper"

RSpec.describe PaymentProviderCustomers::MastercardService do
  subject(:mastercard_service) { described_class.new(mastercard_customer) }

  let(:organization) { create(:organization) }
  let(:customer) { create(:customer, organization:) }
  let(:mastercard_provider) { create(:mastercard_provider, organization:) }
  let(:mastercard_customer) { create(:mastercard_customer, customer:, payment_provider: mastercard_provider) }

  describe "#create" do
    it "returns success with the mastercard customer" do
      result = mastercard_service.create

      expect(result).to be_success
      expect(result.mastercard_customer).to eq(mastercard_customer)
    end
  end

  describe "#update" do
    it "returns success" do
      result = mastercard_service.update

      expect(result).to be_success
    end
  end

  describe "#store_token" do
    it "stores the token on the mastercard customer" do
      result = mastercard_service.store_token(token: "RECURRING_TOKEN_123")

      expect(result).to be_success
      expect(result.mastercard_customer.token).to eq("RECURRING_TOKEN_123")
    end

    it "stores initial_transaction_id when provided" do
      result = mastercard_service.store_token(token: "TOKEN", initial_transaction_id: "TXN_001")

      expect(result).to be_success
      expect(result.mastercard_customer.settings["initial_transaction_id"]).to eq("TXN_001")
    end

    it "does not set initial_transaction_id when not provided" do
      result = mastercard_service.store_token(token: "TOKEN")

      expect(result).to be_success
      expect(result.mastercard_customer.settings["initial_transaction_id"]).to be_nil
    end
  end

  describe "#generate_checkout_url" do
    it "returns not allowed failure" do
      result = mastercard_service.generate_checkout_url

      expect(result).not_to be_success
      expect(result.error).to be_a(BaseService::MethodNotAllowedFailure)
      expect(result.error.code).to eq("feature_not_supported")
    end

    context "when send_webhook is false" do
      it "returns not allowed failure" do
        result = mastercard_service.generate_checkout_url(send_webhook: false)

        expect(result).not_to be_success
        expect(result.error).to be_a(BaseService::MethodNotAllowedFailure)
        expect(result.error.code).to eq("feature_not_supported")
      end
    end
  end
end
