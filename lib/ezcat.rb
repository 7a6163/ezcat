# frozen_string_literal: true

require_relative "ezcat/version"

module Ezcat
  class Error < StandardError; end
  class ConfigurationError < Error; end

  # 沒連上黑貓，請求確定沒送出，可以安全重送。
  class ConnectionError < Error; end

  # 請求已送出但結果不明，單可能已經開了，不可直接重送（見 docs/adr/0001）。
  class UnknownOutcomeError < Error; end

  # 黑貓明確回覆失敗。不附回應內容：錯誤回報服務會連同例外收走裡面的個資。
  class ApiError < Error
    attr_reader :code, :srv_tran_id, :http_status

    def initialize(message, code: nil, srv_tran_id: nil, http_status: nil)
      super(message)
      @code = code
      @srv_tran_id = srv_tran_id
      @http_status = http_status
    end
  end

  class << self
    attr_writer :configuration

    def configuration
      @configuration ||= Configuration.new
    end

    def configure
      yield(configuration)
    end
  end
end

require_relative "ezcat/configuration"
require_relative "ezcat/codec"
require_relative "ezcat/fields"
require_relative "ezcat/client"
