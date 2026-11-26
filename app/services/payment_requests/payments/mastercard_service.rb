# frozen_string_literal: true

module PaymentRequests
  module Payments
    class MastercardService < BaseService
      include Customers::PaymentProviderFinder
      include Updatable

      PROVIDER_NAME = "Mastercard"

      def initialize(payable = nil)
        @payable = payable

        super(nil)
      end

      def call
        generate_payment_url(nil)
      end

      def generate_payment_url(_payment_intent)
        if mastercard_customer.token.present?
          charge_with_token
        else
          initiate_checkout
        end
      rescue LagoHttpClient::HttpError => e
        deliver_error_webhook(e)

        result.third_party_failure!(third_party: PROVIDER_NAME, error_code: e.error_code, error_message: e.error_body)
      end

      def update_payment_status(organization_id:, status:, mastercard_payment:)
        payment = Payment.find_by(provider_payment_id: mastercard_payment.id)
        return result.not_found_failure!(resource: "mastercard_payment") unless payment

        result.payment = payment
        result.payable = payment.payable
        return result if payment.payable.payment_succeeded?

        payment.status = status
        payable_payment_status = payment.payment_provider&.determine_payment_status(payment.status)
        payment.payable_payment_status = payable_payment_status
        payment.save!

        update_payable_payment_status(payment_status: payable_payment_status)
        update_invoices_payment_status(payment_status: payable_payment_status)
        update_invoices_paid_amount_cents(payment_status: payable_payment_status)
        reset_customer_dunning_campaign_status(payable_payment_status)

        PaymentRequestMailer.with(payment_request: payment.payable).requested.deliver_later if result.payable.payment_failed?

        result
      rescue ActiveRecord::RecordInvalid => e
        result.record_validation_failure!(record: e.record)
      rescue BaseService::FailedResult => e
        result.fail_with_error!(e)
      end

      private

      attr_reader :payable

      delegate :organization, :customer, to: :payable

      def charge_with_token
        body = {
          apiOperation: "PAY",
          sourceOfFunds: {token: mastercard_customer.token},
          order: {
            amount: Money.from_cents(payable.total_amount_cents, payable.currency).to_f,
            currency: payable.currency.upcase,
            reference: payable.id
          },
          transaction: {reference: payable.id},
          agreement: {
            id: customer.external_id.presence || customer.id,
            type: "RECURRING"
          }
        }

        response = LagoHttpClient::Client.new(
          "#{mastercard_payment_provider.api_url}/order/#{payable.id}/transaction/#{SecureRandom.uuid}"
        ).post_with_response(body, headers)
        parsed = JSON.parse(response.body)

        transaction_id = parsed.dig("transaction", "id")
        transaction_status = parsed["result"]

        payment = create_payment(transaction_id)
        payable_status = mastercard_payment_provider.determine_payment_status(transaction_status)
        payment.payable_payment_status = payable_status
        payment.save!

        result.payment_url = success_redirect_url
        result
      end

      def initiate_checkout
        body = {
          apiOperation: "INITIATE_CHECKOUT",
          interaction: {
            operation: "AUTHORIZE",
            returnUrl: success_redirect_url
          },
          order: {
            amount: Money.from_cents(payable.total_amount_cents, payable.currency).to_f,
            currency: payable.currency.upcase,
            reference: payable.id,
            description: "Payment for invoices: #{invoice_numbers}"
          }
        }

        response = LagoHttpClient::Client.new(
          "#{mastercard_payment_provider.api_url}/session"
        ).post_with_response(body, headers)
        parsed = JSON.parse(response.body)

        result.payment_url = parsed.dig("checkoutSession", "url") || parsed["successIndicator"]
        result
      end

      def create_payment(provider_payment_id)
        payable.increment_payment_attempts!

        Payment.new(
          organization_id: payable.organization_id,
          payable:,
          customer:,
          payment_provider_id: mastercard_payment_provider.id,
          payment_provider_customer_id: mastercard_customer.id,
          amount_cents: payable.total_amount_cents,
          amount_currency: payable.currency.upcase,
          provider_payment_id: provider_payment_id,
          status: "pending"
        )
      end

      def invoice_numbers
        payable.invoices.pluck(:number).join(", ")
      end

      def success_redirect_url
        mastercard_payment_provider.success_redirect_url.presence ||
          ::PaymentProviders::MastercardProvider::SUCCESS_REDIRECT_URL
      end

      def mastercard_payment_provider
        @mastercard_payment_provider ||= payment_provider(customer)
      end

      def mastercard_customer
        @mastercard_customer ||= customer.mastercard_customer
      end

      def headers
        {
          "Authorization" => "Basic #{mastercard_payment_provider.basic_auth_header}",
          "Content-Type" => "application/json",
          "Accept" => "application/json"
        }
      end

      def deliver_error_webhook(error)
        return unless payable.organization.webhook_endpoints.any?

        SendWebhookJob.perform_later(
          "payment_request.payment_failure",
          payable,
          provider_customer_id: mastercard_customer&.provider_customer_id,
          provider_error: {
            message: error.error_body,
            error_code: error.error_code
          }
        )
      end

      def update_payable_payment_status(payment_status:, deliver_webhook: true)
        UpdateService.call(
          payable: result.payable,
          params: {
            payment_status:,
            ready_for_payment_processing: !payment_status_succeeded?(payment_status)
          },
          webhook_notification: deliver_webhook
        ).raise_if_error!
      end

      def update_invoices_payment_status(payment_status:, deliver_webhook: true)
        result.payable.invoices.each do |invoice|
          Invoices::UpdateService.call(
            invoice:,
            params: {
              payment_status:,
              ready_for_payment_processing: !payment_status_succeeded?(payment_status)
            },
            webhook_notification: deliver_webhook
          ).raise_if_error!
        end
      end

      def payment_status_succeeded?(payment_status)
        payment_status.to_sym == :succeeded
      end

      def reset_customer_dunning_campaign_status(payment_status)
        return unless payment_status_succeeded?(payment_status)
        return unless payable.try(:dunning_campaign)

        customer.reset_dunning_campaign!
      end
    end
  end
end
