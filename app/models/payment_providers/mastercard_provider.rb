# frozen_string_literal: true

module PaymentProviders
  class MastercardProvider < BaseProvider
    MastercardPayment = Data.define(:id, :status, :metadata)

    SUCCESS_REDIRECT_URL = "https://www.mastercard.com/"
    API_URL              = "https://ap-gateway.mastercard.com/api/rest"
    API_VERSION          = "73"

    PROCESSING_STATUSES = %w[PENDING IN_PROGRESS].freeze
    SUCCESS_STATUSES    = %w[CAPTURED AUTHORIZED].freeze
    FAILED_STATUSES     = %w[FAILED EXPIRED CANCELLED DECLINED].freeze

    validates :merchant_id,  presence: true
    validates :api_password, presence: true
    validates :success_redirect_url, url: true, allow_nil: true, length: {maximum: 1024}

    secrets_accessors :merchant_id, :api_password, :webhook_secret

    before_create :generate_webhook_secret

    def payment_type
      "mastercard"
    end

    def api_url
      "#{API_URL}/version/#{API_VERSION}/merchant/#{merchant_id}"
    end

    def basic_auth_header
      ::Base64.strict_encode64("merchant.#{merchant_id}:#{api_password}")
    end

    private

    def generate_webhook_secret
      self.webhook_secret = SecureRandom.hex(32) if webhook_secret.blank?
    end
  end
end