# frozen_string_literal: true

require "rails_helper"

RSpec.describe Mutations::PaymentProviders::Mastercard::Update do
  let(:required_permission) { "organization:integrations:update" }
  let(:membership) { create(:membership) }
  let(:organization) { membership.organization }
  let(:mastercard_provider) { create(:mastercard_provider, organization:) }
  let(:success_redirect_url) { Faker::Internet.url }

  let(:mutation) do
    <<-GQL
      mutation($input: UpdateMastercardPaymentProviderInput!) {
        updateMastercardPaymentProvider(input: $input) {
          id,
          successRedirectUrl
        }
      }
    GQL
  end

  let(:updated_provider) do
    mastercard_provider.tap { |p| p.success_redirect_url = success_redirect_url }
  end
  let(:service_result) { BaseService::Result.new.tap { |r| r.mastercard_provider = updated_provider } }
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
  it_behaves_like "requires permission", "organization:integrations:update"

  it "updates a mastercard provider" do
    result = execute_graphql(
      current_user: membership.user,
      current_organization: organization,
      permissions: [required_permission, "organization:integrations:view"],
      query: mutation,
      variables: {
        input: {
          id: mastercard_provider.id,
          successRedirectUrl: success_redirect_url
        }
      }
    )

    result_data = result["data"]["updateMastercardPaymentProvider"]

    expect(result_data["successRedirectUrl"]).to eq(success_redirect_url)
  end

  context "when success redirect url is nil" do
    let(:success_redirect_url) { nil }

    it "removes success redirect url from the provider" do
      result = execute_graphql(
        current_user: membership.user,
        current_organization: organization,
        permissions: required_permission,
        query: mutation,
        variables: {
          input: {
            id: mastercard_provider.id,
            successRedirectUrl: nil
          }
        }
      )

      result_data = result["data"]["updateMastercardPaymentProvider"]

      expect(result_data["successRedirectUrl"]).to be_nil
    end
  end
end
