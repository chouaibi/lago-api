# frozen_string_literal: true

require "rails_helper"

RSpec.describe PaymentProviderCustomers::MastercardCustomer do
  subject(:mastercard_customer) { build(:mastercard_customer) }

  describe "#require_provider_payment_id?" do
    it "returns false" do
      expect(mastercard_customer.require_provider_payment_id?).to be(false)
    end
  end

  describe "#token" do
    it "returns the stored mastercard_token" do
      customer = build(:mastercard_customer, mastercard_token: "tok_abc")
      expect(customer.token).to eq("tok_abc")
    end

    it "returns nil when no token is stored" do
      expect(mastercard_customer.token).to be_nil
    end
  end

  describe "#token=" do
    it "stores the value via settings" do
      mastercard_customer.token = "new_tok"
      expect(mastercard_customer.mastercard_token).to eq("new_tok")
      expect(mastercard_customer.token).to eq("new_tok")
    end
  end
end
