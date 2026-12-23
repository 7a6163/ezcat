# frozen_string_literal: true

require "ezcat"
require "webmock/rspec"

RSpec.configure do |config|
  config.disable_monkey_patching!
  config.order = :random

  config.before do
    Ezcat.configuration = nil
    Ezcat.configure do |c|
      c.customer_id = "1234567801"
      c.customer_token = "abcd1234"
      c.environment = :sandbox
    end
  end
end
