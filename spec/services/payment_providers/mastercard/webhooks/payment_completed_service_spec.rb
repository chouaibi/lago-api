# frozen_string_literal: true

require "rails_helper"

RSpec.describe PaymentProviders::Mastercard::Webhooks::PaymentCompletedService do
  subject(:payment_completed_service) { described_class.new(organization_id: organization.id, event_json:) }

  let(:organization) { create(:organization) }
  let(:mastercard_provider) { create(:mastercard_provider, organization:) }
  let(:invoice) { create(:invoice, organization:) }
  let(:payment_request) { create(:payment_request, organization:) }

  let(:order_id) { invoice.id }
  let(:event_json) { payload.to_json }

  let(:payload) do
    {
      type: "ORDER.UPDATED",
      order: {
        id: order_id,
        status: "CAPTURED",
        amount: 100.0,
        currency: "USD"
      }
    }
  end

  let(:verification_response) do
    {
      "order" => {
        "id" => order_id,
        "status" => "CAPTURED",
        "amount" => 100.0,
        "currency" => "USD"
      }
    }
  end

  before do
    allow(PaymentProviders::FindService)
      .to receive(:call)
      .with(organization_id: organization.id, payment_provider_type: "mastercard")
      .and_return(double(success?: true, payment_provider: mastercard_provider)) # rubocop:disable RSpec/VerifiedDoubles
  end

  describe "#call" do
    context "when status is successful and payable is an Invoice" do
      let(:http_client) { instance_double(LagoHttpClient::Client) }
      let(:payment_service) { instance_double(Invoices::Payments::MastercardService) }

      before do
        invoice
        allow(LagoHttpClient::Client).to receive(:new).and_return(http_client)
        allow(http_client).to receive(:get).and_return(verification_response)
        allow(Invoices::Payments::MastercardService).to receive(:new).and_return(payment_service)
        allow(payment_service).to receive(:update_payment_status)
          .and_return(instance_double("BaseService::Result", raise_if_error!: nil))
      end

      it "verifies the order and updates payment status" do
        result = payment_completed_service.call

        expect(LagoHttpClient::Client).to have_received(:new)
          .with("#{mastercard_provider.api_url}/order/#{order_id}")
        expect(http_client).to have_received(:get).with(
          headers: {
            "Authorization" => "Basic #{mastercard_provider.basic_auth_header}",
            "Content-Type" => "application/json",
            "Accept" => "application/json"
          }
        )
        expect(payment_service).to have_received(:update_payment_status)
        expect(result).to be_success
      end

      it "builds the mastercard_payment with the correct id and status" do
        payment_completed_service.call

        expect(payment_service).to have_received(:update_payment_status) do |args|
          expect(args[:organization_id]).to eq(organization.id)
          expect(args[:status]).to eq("CAPTURED")
          expect(args[:mastercard_payment].id).to eq(order_id)
          expect(args[:mastercard_payment].status).to eq("CAPTURED")
          expect(args[:mastercard_payment].metadata).to eq(lago_payable_type: "Invoice")
        end
      end
    end

    context "when payable is a PaymentRequest" do
      let(:order_id) { payment_request.id }
      let(:http_client) { instance_double(LagoHttpClient::Client) }
      let(:payment_service) { instance_double(PaymentRequests::Payments::MastercardService) }

      before do
        payment_request
        allow(LagoHttpClient::Client).to receive(:new).and_return(http_client)
        allow(http_client).to receive(:get).and_return(verification_response.merge(
          "order" => verification_response["order"].merge("id" => payment_request.id)
        ))
        allow(PaymentRequests::Payments::MastercardService).to receive(:new).and_return(payment_service)
        allow(payment_service).to receive(:update_payment_status)
          .and_return(instance_double("BaseService::Result", raise_if_error!: nil))
      end

      it "uses the PaymentRequest service" do
        payment_completed_service.call

        expect(PaymentRequests::Payments::MastercardService).to have_received(:new).with(payable: payment_request)
        expect(payment_service).to have_received(:update_payment_status)
      end
    end

    context "when order status is not in SUCCESS_STATUSES" do
      let(:payload) do
        {
          type: "ORDER.UPDATED",
          order: {id: order_id, status: "FAILED"}
        }
      end

      before do
        allow(LagoHttpClient::Client).to receive(:new)
      end

      it "does not process the order" do
        result = payment_completed_service.call

        expect(LagoHttpClient::Client).not_to have_received(:new)
        expect(result).to be_success
      end
    end

    context "when order id is missing" do
      let(:payload) { {type: "ORDER.UPDATED", order: {status: "CAPTURED"}} }

      before do
        allow(LagoHttpClient::Client).to receive(:new)
      end

      it "does not process the order" do
        result = payment_completed_service.call

        expect(LagoHttpClient::Client).not_to have_received(:new)
        expect(result).to be_success
      end
    end

    context "when payment provider is not found" do
      before do
        allow(PaymentProviders::FindService)
          .to receive(:call)
          .and_return(double(success?: false)) # rubocop:disable RSpec/VerifiedDoubles
        allow(LagoHttpClient::Client).to receive(:new)
      end

      it "does not call the http client" do
        result = payment_completed_service.call

        expect(LagoHttpClient::Client).not_to have_received(:new)
        expect(result).to be_success
      end
    end

    context "when order verification returns no status" do
      let(:http_client) { instance_double(LagoHttpClient::Client) }

      before do
        allow(LagoHttpClient::Client).to receive(:new).and_return(http_client)
        allow(http_client).to receive(:get).and_return({"order" => {}})
        allow(Invoices::Payments::MastercardService).to receive(:new)
      end

      it "does not update the payment status" do
        result = payment_completed_service.call

        expect(Invoices::Payments::MastercardService).not_to have_received(:new)
        expect(result).to be_success
      end
    end

    context "when http client raises a LagoHttpClient::HttpError" do
      let(:http_client) { instance_double(LagoHttpClient::Client) }

      before do
        allow(LagoHttpClient::Client).to receive(:new).and_return(http_client)
        allow(http_client).to receive(:get)
          .and_raise(LagoHttpClient::HttpError.new(500, "boom", "https://example.test"))
        allow(Rails.logger).to receive(:error)
        allow(Invoices::Payments::MastercardService).to receive(:new)
      end

      it "logs the error and skips payment update" do
        result = payment_completed_service.call

        expect(Rails.logger).to have_received(:error).with(/Mastercard order verification error/)
        expect(Invoices::Payments::MastercardService).not_to have_received(:new)
        expect(result).to be_success
      end
    end

    context "when no payable matches the order id" do
      let(:order_id) { SecureRandom.uuid }
      let(:http_client) { instance_double(LagoHttpClient::Client) }

      before do
        allow(LagoHttpClient::Client).to receive(:new).and_return(http_client)
        allow(http_client).to receive(:get).and_return(verification_response)
        allow(Invoices::Payments::MastercardService).to receive(:new)
        allow(PaymentRequests::Payments::MastercardService).to receive(:new)
      end

      it "does not call any payment service" do
        result = payment_completed_service.call

        expect(Invoices::Payments::MastercardService).not_to have_received(:new)
        expect(PaymentRequests::Payments::MastercardService).not_to have_received(:new)
        expect(result).to be_success
      end
    end

    context "when order status is AUTHORIZED" do
      let(:payload) do
        {
          type: "ORDER.UPDATED",
          order: {id: order_id, status: "AUTHORIZED"}
        }
      end

      let(:verification_response) do
        {"order" => {"id" => order_id, "status" => "AUTHORIZED"}}
      end

      let(:http_client) { instance_double(LagoHttpClient::Client) }
      let(:payment_service) { instance_double(Invoices::Payments::MastercardService) }

      before do
        invoice
        allow(LagoHttpClient::Client).to receive(:new).and_return(http_client)
        allow(http_client).to receive(:get).and_return(verification_response)
        allow(Invoices::Payments::MastercardService).to receive(:new).and_return(payment_service)
        allow(payment_service).to receive(:update_payment_status)
          .and_return(instance_double("BaseService::Result", raise_if_error!: nil))
      end

      it "processes the order" do
        result = payment_completed_service.call

        expect(payment_service).to have_received(:update_payment_status)
        expect(result).to be_success
      end
    end
  end
end
