# frozen_string_literal: true

require "rails_helper"

RSpec.describe PaymentRequests::Payments::MastercardService do
  subject(:mastercard_service) { described_class.new(payment_request) }

  let(:code) { "mastercard_1" }
  let(:customer) { create(:customer, organization:, external_id: "cust_ext_002", payment_provider_code: code) }
  let(:organization) { create(:organization) }
  let(:mastercard_payment_provider) { create(:mastercard_provider, organization:, code:) }
  let(:mastercard_customer) { create(:mastercard_customer, customer:, payment_provider: mastercard_payment_provider) }

  let(:invoice_1) do
    create(
      :invoice,
      organization:,
      customer:,
      total_amount_cents: 4_000,
      currency: "USD",
      ready_for_payment_processing: true
    )
  end

  let(:invoice_2) do
    create(
      :invoice,
      organization:,
      customer:,
      total_amount_cents: 6_000,
      currency: "USD",
      ready_for_payment_processing: true
    )
  end

  let(:payment_request) do
    create(
      :payment_request,
      organization:,
      customer:,
      amount_cents: 10_000,
      amount_currency: "USD",
      invoices: [invoice_1, invoice_2]
    )
  end

  before do
    mastercard_payment_provider
    mastercard_customer
  end

  describe "#call" do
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
          mastercard_token: "RECURRING_TOKEN_999"
        )
      end
      let(:response_body) { {"result" => "CAPTURED", "transaction" => {"id" => "TXN_999"}} }

      it "returns a success redirect URL" do
        result = mastercard_service.call
        expect(result).to be_success
        expect(result.payment_url).to be_present
      end

      it "creates a Payment record" do
        expect { mastercard_service.call }.to change(Payment, :count).by(1)
      end

      it "sends a PAY request with the stored token" do
        mastercard_service.call

        expect(lago_client).to have_received(:post_with_response) do |body, _headers|
          expect(body[:apiOperation]).to eq("PAY")
          expect(body[:sourceOfFunds][:token]).to eq("RECURRING_TOKEN_999")
          expect(body[:agreement][:type]).to eq("RECURRING")
        end
      end
    end

    context "when customer has no stored token" do
      let(:response_body) { {"checkoutSession" => {"url" => "https://mastercard.com/checkout/sessionXYZ"}} }

      it "returns the checkout session URL" do
        result = mastercard_service.call
        expect(result).to be_success
        expect(result.payment_url).to eq("https://mastercard.com/checkout/sessionXYZ")
      end

      it "sends an INITIATE_CHECKOUT request" do
        mastercard_service.call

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
        result = mastercard_service.call

        expect(result).not_to be_success
        expect(result.error).to be_a(BaseService::ThirdPartyFailure)
        expect(result.error.third_party).to eq("Mastercard")
      end
    end
  end

  describe "#update_payment_status" do
    let(:mastercard_payment) { Struct.new(:id).new("TXN_PR_WEBHOOK_001") }
    let(:payment) do
      create(
        :payment,
        organization:,
        payable: payment_request,
        payment_provider: mastercard_payment_provider,
        payment_provider_customer: mastercard_customer,
        provider_payment_id: "TXN_PR_WEBHOOK_001",
        status: "pending"
      )
    end

    before do
      allow(SendWebhookJob).to receive(:perform_later)
      payment
    end

    it "updates the payment and payable to succeeded" do
      result = mastercard_service.update_payment_status(
        organization_id: organization.id,
        status: "CAPTURED",
        mastercard_payment:
      )

      expect(result).to be_success
      expect(result.payment.payable_payment_status).to eq("succeeded")
      expect(result.payable.reload).to be_payment_succeeded
    end

    it "marks underlying invoices as succeeded" do
      mastercard_service.update_payment_status(
        organization_id: organization.id,
        status: "CAPTURED",
        mastercard_payment:
      )

      expect(invoice_1.reload).to be_payment_succeeded
      expect(invoice_2.reload).to be_payment_succeeded
    end

    it "does not send a payment requested email on success" do
      expect do
        mastercard_service.update_payment_status(
          organization_id: organization.id,
          status: "CAPTURED",
          mastercard_payment:
        )
      end.not_to have_enqueued_mail(PaymentRequestMailer, :requested)
    end

    context "when the payment fails" do
      it "marks the payment as failed" do
        result = mastercard_service.update_payment_status(
          organization_id: organization.id,
          status: "FAILED",
          mastercard_payment:
        )

        expect(result).to be_success
        expect(result.payment.payable_payment_status).to eq("failed")
        expect(result.payable.reload).to be_payment_failed
      end

      it "sends a payment requested email" do
        expect do
          mastercard_service.update_payment_status(
            organization_id: organization.id,
            status: "FAILED",
            mastercard_payment:
          )
        end.to have_enqueued_mail(PaymentRequestMailer, :requested)
          .with(params: {payment_request:}, args: [])
      end
    end

    context "when the status is PENDING" do
      it "maps the status to processing" do
        result = mastercard_service.update_payment_status(
          organization_id: organization.id,
          status: "PENDING",
          mastercard_payment:
        )

        expect(result.payment.payable_payment_status).to eq("processing")
      end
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
