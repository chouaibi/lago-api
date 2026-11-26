# frozen_string_literal: true

module PaymentProviders
  module Mastercard
    module Webhooks
      class PaymentCompletedService < BaseService
        PAYMENT_SERVICE_CLASS_MAP = {
          "Invoice" => Invoices::Payments::MastercardService,
          "PaymentRequest" => PaymentRequests::Payments::MastercardService
        }.freeze

        def initialize(organization_id:, event_json:)
          @organization_id = organization_id
          @event_json = event_json
          super
        end

        def call
          return result unless successful_status?

          order_id = event.dig("order", "id")
          return result unless order_id

          payment_provider_result = PaymentProviders::FindService.call(
            organization_id:,
            payment_provider_type: "mastercard"
          )
          return result unless payment_provider_result.success?

          provider = payment_provider_result.payment_provider
          verified_order = verify_order(provider, order_id)
          return result unless verified_order

          payable = find_payable(order_id)
          return result unless payable

          mastercard_payment = PaymentProviders::MastercardProvider::MastercardPayment.new(
            id: order_id,
            status: verified_order[:status],
            metadata: {lago_payable_type: payable_type(payable)}
          )

          PAYMENT_SERVICE_CLASS_MAP[payable.class.name.demodulize].new(payable:).update_payment_status(
            organization_id:,
            status: verified_order[:status],
            mastercard_payment:
          ).raise_if_error!

          result
        end

        private

        attr_reader :organization_id, :event_json

        def event
          @event ||= JSON.parse(event_json)
        end

        def successful_status?
          status = event.dig("order", "status") || event.dig("transaction", "result")
          PaymentProviders::MastercardProvider::SUCCESS_STATUSES.include?(status)
        end

        def verify_order(provider, order_id)
          response = LagoHttpClient::Client.new(
            "#{provider.api_url}/order/#{order_id}"
          ).get(headers: headers(provider))

          order_status = response.dig("order", "status") || response["result"]
          return nil unless order_status

          {
            id: order_id,
            status: order_status,
            amount_cents: response.dig("order", "amount").to_f,
            currency: response.dig("order", "currency")
          }
        rescue LagoHttpClient::HttpError => e
          Rails.logger.error("Mastercard order verification error: #{e.message}")
          nil
        end

        def find_payable(order_id)
          Invoice.find_by(id: order_id) || PaymentRequest.find_by(id: order_id)
        end

        def payable_type(payable)
          payable.class.name.demodulize
        end

        def headers(provider)
          {
            "Authorization" => "Basic #{provider.basic_auth_header}",
            "Content-Type" => "application/json",
            "Accept" => "application/json"
          }
        end
      end
    end
  end
end
