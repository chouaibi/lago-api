# frozen_string_literal: true

require "rails_helper"

RSpec.describe Mutations::PaymentProviders::Mastercard::Create do
  let(:required_permission) { "organization:integrations:create" }
  let(:membership) { create(:membership) }
  let(:organization) { membership.organization }
  let(:merchant_id) { "MERCHANT_ABC" }
  let(:api_password) { "supersecretpassword" }
  let(:code) { "mastercard_1" }
  let(:name) { "Mastercard 1" }
  let(:success_redirect_url) { Faker::Internet.url }

  let(:mutation) do
    <<-GQL
      mutation($input: AddMastercardPaymentProviderInput!) {
        addMastercardPaymentProvider(input: $input) {
          id,
          code,
          name,
          merchantId,
          apiPassword,
          successRedirectUrl,
          webhookSecret
        }
      }
    GQL
  end

  let(:mastercard_provider) do
    create(
      :mastercard_provider,
      organization:,
      code:,
      name:,
      merchant_id:,
      api_password:,
      success_redirect_url:
    )
  end
  let(:service_result) { BaseService::Result.new.tap { |r| r.mastercard_provider = mastercard_provider } }
  let(:service_double) { instance_double(::PaymentProviders::MastercardService, create_or_update: service_result) }

  before do
    service_class = Class.new do
      def initialize(*) ; end
    end
    stub_const("::PaymentProviders::MastercardService", service_class)
    allow(::PaymentProviders::MastercardService).to receive(:new).and_return(service_double)
  end

  it_behaves_like "requires current user"
  it_behaves_like "requires current organization"
  it_behaves_like "requires permission", "organization:integrations:create"

  it "creates a mastercard provider" do
    result = execute_graphql(
      current_user: membership.user,
      current_organization: organization,
      permissions: [required_permission, "organization:integrations:view"],
      query: mutation,
      variables: {input: {
        code:,
        name:,
        merchantId: merchant_id,
        apiPassword: api_password,
        successRedirectUrl: success_redirect_url
      }}
    )

    result_data = result["data"]["addMastercardPaymentProvider"]

    expect(result_data["id"]).to eq(mastercard_provider.id)
    expect(result_data["code"]).to eq(code)
    expect(result_data["name"]).to eq(name)
    expect(result_data["successRedirectUrl"]).to eq(success_redirect_url)
    expect(result_data["webhookSecret"]).to be_present
  end

  it "returns obfuscated merchant_id and api_password fields" do
    result = execute_graphql(
      current_user: membership.user,
      current_organization: organization,
      permissions: [required_permission, "organization:integrations:view"],
      query: mutation,
      variables: {input: {
        code:,
        name:,
        merchantId: merchant_id,
        apiPassword: api_password,
        successRedirectUrl: success_redirect_url
      }}
    )

    result_data = result["data"]["addMastercardPaymentProvider"]

    expect(result_data["merchantId"]).to include("•")
    expect(result_data["apiPassword"]).to include("•")
  end
end
