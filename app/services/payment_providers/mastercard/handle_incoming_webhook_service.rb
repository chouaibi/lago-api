# frozen_string_literal: true

module PaymentProviders
  module Mastercard
    class HandleIncomingWebhookService < BaseService
      Result = BaseResult[:event]

      def initialize(organization_id:, body:, signature:, code: nil)
        @organization_id = organization_id
        @body = body
        @signature = signature
        @code = code

        super
      end

      def call
        payment_provider_result = PaymentProviders::FindService.call(
          organization_id:,
          code:,
          payment_provider_type: "mastercard"
        )
        return payment_provider_result unless payment_provider_result.success?

        webhook_secret = payment_provider_result.payment_provider.webhook_secret
        return result.service_failure!(code: "webhook_error", message: "Webhook secret is missing") if webhook_secret.blank?

        # Signature verification: literal compare (Flutterwave pattern).
        # To upgrade to HMAC-SHA256: replace with
        #   OpenSSL::HMAC.hexdigest("SHA256", webhook_secret, body) == signature
        unless webhook_secret == signature
          return result.service_failure!(code: "webhook_error", message: "Invalid webhook secret")
        end

        PaymentProviders::Mastercard::HandleEventJob.perform_later(
          organization: payment_provider_result.payment_provider.organization,
          event: body
        )

        result.event = body
        result
      end

      private

      attr_reader :organization_id, :body, :signature, :code
    end
  end
end
