# frozen_string_literal: true

require_relative "ezcat/version"

module Ezcat
  class Error < StandardError; end
  class ConfigurationError < Error; end

  # Never connected, so the request was not sent. Safe to resend.
  class ConnectionError < Error; end

  # The request was sent but the outcome is unknown: the waybill may already exist.
  # Do not blindly resend (see docs/adr/0001).
  class UnknownOutcomeError < Error; end

  # T-Cat explicitly reported a failure. The response body is left out on purpose:
  # error reporters collect exception state, and the body holds personal data.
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
