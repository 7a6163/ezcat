# frozen_string_literal: true

require "uri"

module Ezcat
  class Configuration
    BASE_URLS = {
      sandbox: "https://egs.suda.com.tw:8443/api/Egs",
      production: "https://api.suda.com.tw/api/Egs"
    }.freeze

    attr_accessor :customer_id, :customer_token, :environment, :timeout
    attr_writer :base_url

    def initialize
      @timeout = 120 # the spec asks for at least 120 seconds
    end

    def base_url
      url = @base_url || BASE_URLS[environment&.to_sym]
      raise ConfigurationError, "environment must be one of #{BASE_URLS.keys.inspect} (got #{environment.inspect})" unless url
      raise ConfigurationError, "base_url must use https" unless url.start_with?("https://")

      url
    end

    # to_s: an unquoted ID in YAML loads as an Integer, and the API wants a string.
    def credentials
      { customer_id: customer_id.to_s, customer_token: customer_token.to_s }.each do |name, value|
        raise ConfigurationError, "#{name} is not set" if value.empty?
      end
    end

    # The default inspect would print the token into logs.
    def inspect
      "#<#{self.class} customer_id=#{customer_id.inspect} environment=#{environment.inspect}>"
    end
  end
end
