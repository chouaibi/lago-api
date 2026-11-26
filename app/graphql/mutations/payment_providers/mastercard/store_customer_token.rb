# frozen_string_literal: true

module Mutations
  module PaymentProviders
    module Mastercard
      class StoreCustomerToken < BaseMutation
        include AuthenticableApiUser
        include RequiredOrganization

        REQUIRED_PERMISSION = "organization:integrations:update"

        graphql_name "StoreMastercardCustomerToken"
        description "Store a Mastercard recurring token for a customer (called by LeadsHook after card setup)"

        argument :customer_id, ID, required: true
        argument :token, String, required: true

        type Types::Customers::Object

        def resolve(customer_id:, token:)
          customer = current_organization.customers.find(customer_id)
          result = ::PaymentProviderCustomers::MastercardService
            .new(customer.mastercard_customer)
            .store_token(token:)
          result.success? ? result.mastercard_customer.customer : result_error(result)
        end
      end
    end
  end
end
