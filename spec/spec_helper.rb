# frozen_string_literal: true

# mutant 會在同一個行程裡反覆跑測試，覆蓋率報告會互相覆蓋，所以跳過
unless defined?(Mutant)
  require "simplecov"
  require "simplecov-cobertura"

  SimpleCov.start do
    enable_coverage :branch
    skip "/spec/"
    formatter SimpleCov::Formatter::CoberturaFormatter
  end
end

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
