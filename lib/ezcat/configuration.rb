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
      @timeout = 120 # 規格要求至少 120 秒
    end

    def base_url
      url = @base_url || BASE_URLS[environment&.to_sym]
      raise ConfigurationError, "environment 須為 #{BASE_URLS.keys.inspect} 之一（目前 #{environment.inspect}）" unless url
      raise ConfigurationError, "base_url 須為 https" unless url.start_with?("https://")

      url
    end

    # to_s：YAML 裡沒加引號的代號會是 Integer，API 要字串。
    def credentials
      { customer_id: customer_id.to_s, customer_token: customer_token.to_s }.each do |name, value|
        raise ConfigurationError, "#{name} 未設定" if value.empty?
      end
    end

    # 預設的 inspect 會把授權碼印進 log。
    def inspect
      "#<#{self.class} customer_id=#{customer_id.inspect} environment=#{environment.inspect}>"
    end
  end
end
