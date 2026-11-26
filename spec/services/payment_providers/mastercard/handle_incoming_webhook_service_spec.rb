# frozen_string_literal: true

require "rails_helper"

RSpec.describe PaymentProviders::Mastercard::HandleIncomingWebhookService do
  subject(:webhook_service) { described_class.new(organization_id:, body:, signature:, code:) }

  let(:organization) { create(:organization) }
  let(:organization_id) { organization.id }
  let(:mastercard_provider) { create(:mastercard_provider, organization:, webhook_secret:) }
  let(:webhook_secret) { "webhook_secret_hash" }
  let(:code) { mastercard_provider.code }
  let(:body) { payload.to_json }
  let(:signature) { webhook_secret }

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
    context "when signature is valid" do
      it "enqueues the webhook processing job" do
        expect { webhook_service.call }.to have_enqueued_job(PaymentProviders::Mastercard::HandleEventJob)
      end

      it "returns success result" do
        result = webhook_service.call
        expect(result).to be_success
        expect(result.event).to eq(body)
      end
    end

    context "when signature is invalid" do
      let(:signature) { "invalid_signature" }

      it "returns service failure with webhook_error code" do
        result = webhook_service.call
        expect(result).not_to be_success
        expect(result.error.code).to eq("webhook_error")
        expect(result.error.message).to eq("webhook_error: Invalid webhook secret")
      end

      it "does not enqueue the job" do
        expect { webhook_service.call }.not_to have_enqueued_job(PaymentProviders::Mastercard::HandleEventJob)
      end
    end

    context "when webhook secret is missing" do
      let(:webhook_secret) { nil }
      let(:signature) { nil }

      before do
        secrets = JSON.parse(mastercard_provider.secrets || "{}")
        secrets.delete("webhook_secret")
        mastercard_provider.update!(secrets: secrets.to_json)
      end

      it "returns service failure" do
        result = webhook_service.call
        expect(result).not_to be_success
        expect(result.error.code).to eq("webhook_error")
        expect(result.error.message).to eq("webhook_error: Webhook secret is missing")
      end
    end

    context "when payment provider is not found" do
      let(:code) { "non_existent_code" }

      it "returns failure" do
        result = webhook_service.call
        expect(result).not_to be_success
      end
    end
  end
end
