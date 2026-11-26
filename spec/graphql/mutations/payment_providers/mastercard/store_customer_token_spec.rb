# frozen_string_literal: true

require "rails_helper"

RSpec.describe Mutations::PaymentProviders::Mastercard::StoreCustomerToken do
  let(:required_permission) { "organization:integrations:update" }
  let(:membership) { create(:membership) }
  let(:organization) { membership.organization }
  let(:mastercard_provider) { create(:mastercard_provider, organization:) }
  let(:customer) { create(:customer, organization:) }
  let(:mastercard_customer) do
    create(:mastercard_customer, customer:, organization:, payment_provider: mastercard_provider)
  end
  let(:token) { "tok_recurring_123" }

  let(:mutation) do
    <<-GQL
      mutation($input: StoreMastercardCustomerTokenInput!) {
        storeMastercardCustomerToken(input: $input) {
          id
        }
      }
    GQL
  end

  let(:service_result) { BaseService::Result.new.tap { |r| r.mastercard_customer = mastercard_customer } }
  let(:service_double) { instance_double(::PaymentProviderCustomers::MastercardService, store_token: service_result) }

  before do
    mastercard_customer
    service_class = Class.new do
      def initialize(*) ; end
    end
    stub_const("::PaymentProviderCustomers::MastercardService", service_class)
    allow(::PaymentProviderCustomers::MastercardService).to receive(:new).and_return(service_double)
  end

  it_behaves_like "requires current user"
  it_behaves_like "requires current organization"
  it_behaves_like "requires permission", "organization:integrations:update"

  it "stores the token on the customer's mastercard_customer" do
    execute_graphql(
      current_user: membership.user,
      current_organization: organization,
      permissions: required_permission,
      query: mutation,
      variables: {input: {customerId: customer.id, token:}}
    )

    expect(::PaymentProviderCustomers::MastercardService).to have_received(:new).with(mastercard_customer)
    expect(service_double).to have_received(:store_token).with(token:)
  end

  it "returns the customer object" do
    result = execute_graphql(
      current_user: membership.user,
      current_organization: organization,
      permissions: required_permission,
      query: mutation,
      variables: {input: {customerId: customer.id, token:}}
    )

    result_data = result["data"]["storeMastercardCustomerToken"]
    expect(result_data["id"]).to eq(customer.id)
  end
end
