# frozen_string_literal: true

require "rails_helper"

RSpec.describe PaymentProviders::Mastercard::HandleEventJob do
  subject(:handle_event_job) { described_class.new }

  let(:organization) { create(:organization) }
  let(:event_json) { {type: "ORDER.UPDATED", order: {id: "x", status: "CAPTURED"}}.to_json }

  describe "#perform" do
    it "calls the HandleEventService" do
      allow(PaymentProviders::Mastercard::HandleEventService)
        .to receive(:call!)

      handle_event_job.perform(organization:, event: event_json)

      expect(PaymentProviders::Mastercard::HandleEventService)
        .to have_received(:call!)
        .with(organization:, event_json: event_json)
    end
  end

  describe "queue configuration" do
    context "when SIDEKIQ_PAYMENTS is true" do
      before { ENV["SIDEKIQ_PAYMENTS"] = "true" }
      after { ENV.delete("SIDEKIQ_PAYMENTS") }

      it "uses the payments queue" do
        expect {
          described_class.perform_later(organization:, event: "test")
        }.to have_enqueued_job.on_queue("payments")
      end
    end

    context "when SIDEKIQ_PAYMENTS is not set" do
      before { ENV.delete("SIDEKIQ_PAYMENTS") }

      it "uses the providers queue" do
        expect {
          described_class.perform_later(organization:, event: "test")
        }.to have_enqueued_job.on_queue("providers")
      end
    end
  end
end
