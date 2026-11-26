# frozen_string_literal: true

require "rails_helper"

RSpec.describe PaymentProviders::MastercardProvider do
  subject(:mastercard_provider) { build(:mastercard_provider) }

  describe "validations" do
    it { is_expected.to validate_presence_of(:merchant_id) }
    it { is_expected.to validate_presence_of(:api_password) }
    it { is_expected.to validate_presence_of(:name) }
    it { is_expected.to allow_value(nil).for(:success_redirect_url) }
    it { is_expected.to allow_value("https://example.com/success").for(:success_redirect_url) }
    it { is_expected.not_to allow_value("invalid-url").for(:success_redirect_url) }
    it { is_expected.not_to allow_value("a" * 1025).for(:success_redirect_url) }

    it "validates uniqueness of the code" do
      expect(mastercard_provider).to validate_uniqueness_of(:code).scoped_to(:organization_id)
    end
  end

  describe "constants" do
    it "defines success redirect URL" do
      expect(described_class::SUCCESS_REDIRECT_URL).to eq("https://www.mastercard.com/")
    end

    it "defines API URL" do
      expect(described_class::API_URL).to eq("https://ap-gateway.mastercard.com/api/rest")
    end

    it "defines API version" do
      expect(described_class::API_VERSION).to eq("73")
    end

    it "defines processing statuses" do
      expect(described_class::PROCESSING_STATUSES).to eq(%w[PENDING IN_PROGRESS])
    end

    it "defines success statuses" do
      expect(described_class::SUCCESS_STATUSES).to eq(%w[CAPTURED AUTHORIZED])
    end

    it "defines failed statuses" do
      expect(described_class::FAILED_STATUSES).to eq(%w[FAILED EXPIRED CANCELLED DECLINED])
    end
  end

  describe "#payment_type" do
    it "returns mastercard" do
      expect(mastercard_provider.payment_type).to eq("mastercard")
    end
  end

  describe "#api_url" do
    it "returns the constructed API URL including merchant id" do
      provider = build(:mastercard_provider, merchant_id: "MID123")
      expect(provider.api_url).to eq("https://ap-gateway.mastercard.com/api/rest/version/73/merchant/MID123")
    end
  end

  describe "#basic_auth_header" do
    it "returns Base64-encoded credentials" do
      provider = build(:mastercard_provider, merchant_id: "MID123", api_password: "secretpw")
      expected = Base64.strict_encode64("merchant.MID123:secretpw")
      expect(provider.basic_auth_header).to eq(expected)
    end
  end

  describe "webhook_secret generation" do
    context "when creating a new provider" do
      it "generates a webhook secret" do
        provider = create(:mastercard_provider)
        expect(provider.webhook_secret).to be_present
        expect(provider.webhook_secret.length).to eq(64)
      end

      it "generates different secrets for different providers" do
        provider1 = create(:mastercard_provider)
        provider2 = create(:mastercard_provider)
        expect(provider1.webhook_secret).not_to eq(provider2.webhook_secret)
      end

      it "does not override existing webhook secret" do
        existing_secret = "existing_secret"
        provider = described_class.new(
          organization: create(:organization),
          name: "Test Provider",
          code: "test_provider",
          merchant_id: "MID",
          api_password: "pw",
          webhook_secret: existing_secret
        )
        provider.save!
        expect(provider.reload.webhook_secret).to eq(existing_secret)
      end
    end
  end

  describe "MastercardPayment" do
    it "defines a data structure for payments" do
      payment = described_class::MastercardPayment.new(
        id: "12345",
        status: "CAPTURED",
        metadata: {amount: 1000}
      )

      expect(payment.id).to eq("12345")
      expect(payment.status).to eq("CAPTURED")
      expect(payment.metadata).to eq({amount: 1000})
    end
  end

  describe "secrets accessors" do
    it "provides access to merchant_id through secrets" do
      provider = create(:mastercard_provider, merchant_id: "MID-123")
      expect(provider.merchant_id).to eq("MID-123")
    end

    it "provides access to api_password through secrets" do
      provider = create(:mastercard_provider, api_password: "test_password")
      expect(provider.api_password).to eq("test_password")
    end

    it "provides access to webhook_secret through secrets" do
      provider = create(:mastercard_provider)
      expect(provider.webhook_secret).to be_present
    end
  end
end
