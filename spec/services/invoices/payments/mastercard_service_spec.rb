# frozen_string_literal: true

require "rails_helper"

RSpec.describe Invoices::Payments::MastercardService do
  subject(:mastercard_service) { described_class.new(invoice) }

  let(:code) { "mastercard_1" }
  let(:customer) { create(:customer, organization:, external_id: "cust_ext_001", payment_provider_code: code) }
  let(:organization) { create(:organization) }
  let(:mastercard_payment_provider) { create(:mastercard_provider, organization:, code:) }
  let(:mastercard_customer) { create(:mastercard_customer, customer:, payment_provider: mastercard_payment_provider) }
  let(:invoice) do
    create(
      :invoice,
      organization:,
      customer:,
      total_amount_cents: 10_000,
      currency: "USD",
      ready_for_payment_processing: true
    )
  end

  before do
    mastercard_payment_provider
    mastercard_customer
  end

  describe "#generate_payment_url" do
    let(:lago_client) { instance_double(LagoHttpClient::Client) }
    let(:response) { instance_double(Net::HTTPResponse, body: response_body.to_json) }

    before do
      allow(LagoHttpClient::Client).to receive(:new).and_return(lago_client)
      allow(lago_client).to receive(:post_with_response).and_return(response)
    end

    context "when customer has a stored token" do
      let(:mastercard_customer) do
        create(
          :mastercard_customer,
          customer:,
          payment_provider: mastercard_payment_provider,
          mastercard_token: "RECURRING_TOKEN_123"
        )
      end
      let(:response_body) { {"result" => "CAPTURED", "transaction" => {"id" => "TXN_123"}} }

      it "returns a success redirect URL" do
        result = mastercard_service.generate_payment_url(nil)
        expect(result).to be_success
        expect(result.payment_url).to be_present
      end

      it "creates a Payment record" do
        expect { mastercard_service.generate_payment_url(nil) }
          .to change(Payment, :count).by(1)
      end

      it "sends a PAY request to Mastercard API with the stored token" do
        mastercard_service.generate_payment_url(nil)

        expect(lago_client).to have_received(:post_with_response) do |body, _headers|
          expect(body[:apiOperation]).to eq("PAY")
          expect(body[:sourceOfFunds][:token]).to eq("RECURRING_TOKEN_123")
          expect(body[:agreement][:type]).to eq("RECURRING")
        end
      end
    end

    context "when customer has no stored token" do
      let(:response_body) { {"checkoutSession" => {"url" => "https://mastercard.com/checkout/session123"}} }

      it "returns the checkout session URL" do
        result = mastercard_service.generate_payment_url(nil)
        expect(result).to be_success
        expect(result.payment_url).to eq("https://mastercard.com/checkout/session123")
      end

      it "sends an INITIATE_CHECKOUT request" do
        mastercard_service.generate_payment_url(nil)

        expect(lago_client).to have_received(:post_with_response) do |body, _headers|
          expect(body[:apiOperation]).to eq("INITIATE_CHECKOUT")
        end
      end
    end

    context "when the Mastercard API returns an HTTP error" do
      let(:response_body) { {} }
      let(:error_body) { {error: {cause: "INVALID_REQUEST"}}.to_json }

      before do
        allow(lago_client).to receive(:post_with_response)
          .and_raise(::LagoHttpClient::HttpError.new(400, error_body, nil))
      end

      it "returns a third-party failure" do
        result = mastercard_service.generate_payment_url(nil)

        expect(result).not_to be_success
        expect(result.error).to be_a(BaseService::ThirdPartyFailure)
        expect(result.error.third_party).to eq("Mastercard")
      end
    end
  end

  describe "#update_payment_status" do
    let(:mastercard_payment) { Struct.new(:id).new("TXN_WEBHOOK_001") }
    let(:payment) do
      create(
        :payment,
        organization:,
        payable: invoice,
        payment_provider: mastercard_payment_provider,
        payment_provider_customer: mastercard_customer,
        provider_payment_id: "TXN_WEBHOOK_001",
        status: "pending"
      )
    end

    before do
      allow(SendWebhookJob).to receive(:perform_later)
      payment
    end

    it "updates the payment status to succeeded" do
      result = mastercard_service.update_payment_status(
        organization_id: organization.id,
        status: "CAPTURED",
        mastercard_payment:
      )

      expect(result).to be_success
      expect(result.payment.payable_payment_status).to eq("succeeded")
    end

    it "enqueues a payment.succeeded webhook on success" do
      mastercard_service.update_payment_status(
        organization_id: organization.id,
        status: "CAPTURED",
        mastercard_payment:
      )

      expect(SendWebhookJob).to have_received(:perform_later).with("payment.succeeded", Payment)
    end

    it "maps FAILED status to failed" do
      result = mastercard_service.update_payment_status(
        organization_id: organization.id,
        status: "FAILED",
        mastercard_payment:
      )

      expect(result.payment.payable_payment_status).to eq("failed")
    end

    it "maps PENDING status to processing" do
      result = mastercard_service.update_payment_status(
        organization_id: organization.id,
        status: "PENDING",
        mastercard_payment:
      )

      expect(result.payment.payable_payment_status).to eq("processing")
    end

    context "when the payment is not found" do
      let(:mastercard_payment) { Struct.new(:id).new("NONEXISTENT") }

      it "returns a not-found failure" do
        result = mastercard_service.update_payment_status(
          organization_id: organization.id,
          status: "CAPTURED",
          mastercard_payment:
        )

        expect(result).not_to be_success
        expect(result.error).to be_a(BaseService::NotFoundFailure)
      end
    end
  end
end
