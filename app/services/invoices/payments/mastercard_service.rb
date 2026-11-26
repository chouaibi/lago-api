# frozen_string_literal: true

module Invoices
  module Payments
    class MastercardService < BaseService
      include Customers::PaymentProviderFinder

      PROVIDER_NAME = "Mastercard"

      def initialize(invoice = nil)
        @invoice = invoice
        super
      end

      def generate_payment_url(payment_intent)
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
        result.invoice = payment.payable
        return result if payment.payable.payment_succeeded?

        payment.status = status
        payable_payment_status = payment.payment_provider&.determine_payment_status(payment.status)
        payment.payable_payment_status = payable_payment_status
        payment.save!

        deliver_webhook if payable_payment_status.to_sym == :succeeded
        update_invoice_payment_status(payment_status: payable_payment_status)

        result
      rescue ActiveRecord::RecordInvalid => e
        result.record_validation_failure!(record: e.record)
      rescue BaseService::FailedResult => e
        result.fail_with_error!(e)
      end

      private

      attr_accessor :invoice

      delegate :organization, :customer, to: :invoice

      def charge_with_token
        body = {
          apiOperation: "PAY",
          sourceOfFunds: {token: mastercard_customer.token},
          order: {
            amount: Money.from_cents(invoice.total_due_amount_cents, invoice.currency).to_f,
            currency: invoice.currency.upcase,
            reference: invoice.id
          },
          transaction: {reference: invoice.id},
          agreement: {
            id: customer.external_id.presence || customer.id,
            type: "RECURRING"
          }
        }

        response = LagoHttpClient::Client.new(
          "#{mastercard_payment_provider.api_url}/order/#{invoice.id}/transaction/#{SecureRandom.uuid}"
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
            amount: Money.from_cents(invoice.total_due_amount_cents, invoice.currency).to_f,
            currency: invoice.currency.upcase,
            reference: invoice.id,
            description: "Invoice ##{invoice.number}"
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
        increment_payment_attempts

        Payment.new(
          organization_id: invoice.organization_id,
          payable: invoice,
          customer:,
          payment_provider_id: mastercard_payment_provider.id,
          payment_provider_customer_id: mastercard_customer.id,
          amount_cents: invoice.total_due_amount_cents,
          amount_currency: invoice.currency,
          provider_payment_id: provider_payment_id,
          status: "pending"
        )
      end

      def increment_payment_attempts
        invoice.update!(payment_attempts: invoice.payment_attempts + 1)
      end

      def update_invoice_payment_status(payment_status:)
        @invoice = result.invoice

        params = {
          payment_status:,
          ready_for_payment_processing: payment_status.to_sym != :succeeded
        }

        if payment_status.to_sym == :succeeded
          total_paid_amount_cents = invoice.payments.where(payable_payment_status: :succeeded).sum(:amount_cents)
          params[:total_paid_amount_cents] = total_paid_amount_cents
        end

        result = Invoices::UpdateService.call(invoice:, params:, webhook_notification: true)
        result.raise_if_error!
      end

      def deliver_webhook
        SendWebhookJob.perform_later("payment.succeeded", result.payment)
      end

      def deliver_error_webhook(error)
        DeliverErrorWebhookService.call_async(invoice, {
          provider_customer_id: mastercard_customer&.provider_customer_id,
          provider_error: {
            message: error.error_body,
            error_code: error.error_code
          }
        })
      end

      def mastercard_payment_provider
        @mastercard_payment_provider ||= payment_provider(customer)
      end

      def mastercard_customer
        @mastercard_customer ||= customer.mastercard_customer
      end

      def success_redirect_url
        mastercard_payment_provider.success_redirect_url.presence ||
          ::PaymentProviders::MastercardProvider::SUCCESS_REDIRECT_URL
      end

      def headers
        {
          "Authorization" => "Basic #{mastercard_payment_provider.basic_auth_header}",
          "Content-Type" => "application/json",
          "Accept" => "application/json"
        }
      end
    end
  end
end
