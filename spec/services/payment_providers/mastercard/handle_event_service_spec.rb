# frozen_string_literal: true

require "rails_helper"

RSpec.describe PaymentProviders::Mastercard::HandleEventService do
  subject(:handle_event_service) { described_class.new(organization:, event_json:) }

  let(:organization) { create(:organization) }
  let(:event_json) { payload.to_json }

  let(:payload) do
    {
      type: "ORDER.UPDATED",
      order: {
        id: "some_order_id",
        status: "CAPTURED"
      }
    }
  end

  describe "#call" do
    context "when event type is ORDER.UPDATED" do
      it "calls the PaymentCompletedService" do
        allow(PaymentProviders::Mastercard::Webhooks::PaymentCompletedService)
          .to receive(:call!)

        result = handle_event_service.call

        expect(PaymentProviders::Mastercard::Webhooks::PaymentCompletedService)
          .to have_received(:call!)
          .with(organization_id: organization.id, event_json:)
        expect(result).to be_success
      end

      it "returns success even if the underlying service raises an error" do
        allow(PaymentProviders::Mastercard::Webhooks::PaymentCompletedService)
          .to receive(:call!).and_raise(StandardError.new("Service error"))

        expect { handle_event_service.call }.not_to raise_error
      end
    end

    context "when event type is PAYMENT.CAPTURED" do
      let(:payload) do
        {
          type: "PAYMENT.CAPTURED",
          order: {
            id: "some_order_id",
            status: "CAPTURED"
          }
        }
      end

      it "calls the PaymentCompletedService" do
        allow(PaymentProviders::Mastercard::Webhooks::PaymentCompletedService)
          .to receive(:call!)

        result = handle_event_service.call

        expect(PaymentProviders::Mastercard::Webhooks::PaymentCompletedService)
          .to have_received(:call!)
          .with(organization_id: organization.id, event_json:)
        expect(result).to be_success
      end
    end

    context "when event type is not supported" do
      let(:payload) do
        {
          type: "ORDER.CANCELLED",
          order: {id: "some_order_id"}
        }
      end

      it "does not call any webhook service" do
        allow(PaymentProviders::Mastercard::Webhooks::PaymentCompletedService)
          .to receive(:call!)

        result = handle_event_service.call

        expect(PaymentProviders::Mastercard::Webhooks::PaymentCompletedService)
          .not_to have_received(:call!)
        expect(result).to be_success
      end
    end

    context "when type key is missing" do
      let(:payload) { {order: {id: "some_order_id"}} }

      it "does not call any webhook service" do
        allow(PaymentProviders::Mastercard::Webhooks::PaymentCompletedService)
          .to receive(:call!)

        result = handle_event_service.call

        expect(PaymentProviders::Mastercard::Webhooks::PaymentCompletedService)
          .not_to have_received(:call!)
        expect(result).to be_success
      end
    end

    context "when event_json is invalid JSON" do
      let(:event_json) { "not-json" }

      it "raises a JSON parse error" do
        expect { handle_event_service.call }.to raise_error(JSON::ParserError)
      end
    end
  end
end
