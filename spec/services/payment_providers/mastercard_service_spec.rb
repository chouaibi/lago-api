# frozen_string_literal: true

require "rails_helper"

RSpec.describe PaymentProviders::MastercardService do
  subject(:mastercard_service) { described_class.new }

  include_context "with mocked security logger"

  let(:organization) { create(:organization) }

  describe "#create_or_update" do
    let(:args) do
      {
        organization: organization,
        code: "mastercard_1",
        name: "Mastercard Provider",
        merchant_id: "MERCHANT_123",
        api_password: "secret_pass",
        success_redirect_url: "https://example.com/success"
      }
    end

    context "when creating a new provider" do
      it "creates a new mastercard provider" do
        result = mastercard_service.create_or_update(**args)

        expect(result).to be_success
        expect(result.mastercard_provider).to be_a(PaymentProviders::MastercardProvider)
        expect(result.mastercard_provider.organization_id).to eq(organization.id)
        expect(result.mastercard_provider.code).to eq("mastercard_1")
        expect(result.mastercard_provider.name).to eq("Mastercard Provider")
        expect(result.mastercard_provider.merchant_id).to eq("MERCHANT_123")
        expect(result.mastercard_provider.api_password).to eq("secret_pass")
        expect(result.mastercard_provider.success_redirect_url).to eq("https://example.com/success")
      end

      it_behaves_like "produces a security log", "integration.created" do
        before { mastercard_service.create_or_update(**args) }
      end
    end

    context "when updating an existing provider" do
      let(:existing_provider) do
        create(
          :mastercard_provider,
          organization: organization,
          code: "mastercard_1",
          name: "Old Name",
          merchant_id: "OLD_MERCHANT",
          api_password: "old_password",
          success_redirect_url: "https://old.example.com"
        )
      end

      before { existing_provider }

      it "updates the existing provider" do
        result = mastercard_service.create_or_update(**args)

        expect(result).to be_success
        expect(result.mastercard_provider.id).to eq(existing_provider.id)
        expect(result.mastercard_provider.name).to eq("Mastercard Provider")
        expect(result.mastercard_provider.merchant_id).to eq("MERCHANT_123")
        expect(result.mastercard_provider.api_password).to eq("secret_pass")
        expect(result.mastercard_provider.success_redirect_url).to eq("https://example.com/success")
      end

      it_behaves_like "produces a security log", "integration.updated" do
        before { mastercard_service.create_or_update(**args) }
      end

      context "when code is updated" do
        let(:customer) { create(:customer, organization: organization, payment_provider_code: "mastercard_1") }
        let!(:mastercard_customer) do
          create(:mastercard_customer, customer: customer, payment_provider: existing_provider)
        end

        let(:args) do
          {
            organization: organization,
            id: existing_provider.id,
            code: "mastercard_2",
            name: "Updated Mastercard Provider",
            merchant_id: "MERCHANT_UPDATED",
            api_password: "updated_password",
            success_redirect_url: "https://updated.example.com"
          }
        end

        it "updates the provider and associated customer codes" do
          result = mastercard_service.create_or_update(**args)

          expect(result).to be_success
          expect(result.mastercard_provider.code).to eq("mastercard_2")
          mastercard_customer.reload
          expect(mastercard_customer.customer.payment_provider_code).to eq("mastercard_2")
        end
      end
    end

    context "when partial update with only specific fields" do
      let(:existing_provider) do
        create(
          :mastercard_provider,
          organization: organization,
          code: "mastercard_1",
          name: "Original Name",
          merchant_id: "ORIGINAL_MERCHANT",
          api_password: "original_password",
          success_redirect_url: "https://original.example.com"
        )
      end

      before { existing_provider }

      it "updates only the provided fields" do
        partial_args = {
          organization: organization,
          id: existing_provider.id,
          name: "Updated Name Only"
        }

        result = mastercard_service.create_or_update(**partial_args)

        expect(result).to be_success
        expect(result.mastercard_provider.name).to eq("Updated Name Only")
        expect(result.mastercard_provider.merchant_id).to eq("ORIGINAL_MERCHANT")
        expect(result.mastercard_provider.api_password).to eq("original_password")
        expect(result.mastercard_provider.success_redirect_url).to eq("https://original.example.com")
      end
    end

    context "when validation fails" do
      let(:args) do
        {
          organization: organization,
          code: "mastercard_test",
          name: "",
          merchant_id: "MERCHANT_123",
          api_password: "secret_pass"
        }
      end

      it "returns a failure result with validation errors" do
        result = mastercard_service.create_or_update(**args)

        expect(result).not_to be_success
        expect(result.error).to be_a(BaseService::ValidationFailure)
      end
    end

    context "when finding existing provider by code" do
      let(:existing_provider) do
        create(
          :mastercard_provider,
          organization: organization,
          code: "mastercard_1"
        )
      end

      before { existing_provider }

      it "finds and updates the existing provider by code" do
        update_args = args.merge(code: "mastercard_1", name: "Updated via Code")

        result = mastercard_service.create_or_update(**update_args)

        expect(result).to be_success
        expect(result.mastercard_provider.id).to eq(existing_provider.id)
        expect(result.mastercard_provider.name).to eq("Updated via Code")
      end
    end
  end
end
