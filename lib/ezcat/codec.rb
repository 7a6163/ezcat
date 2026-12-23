# frozen_string_literal: true

require "date"
require "time"

module Ezcat
  # Ruby 值與規格電文之間的雙向轉換。
  module Codec
    CODES = {
      thermosphere: { ambient: "0001", refrigerated: "0002", frozen: "0003" },
      spec: { 60 => "0001", 90 => "0002", 120 => "0003", 150 => "0004" },
      receipt_location: { home: "01", depot: "02" },
      delivery_time: { morning: "01", afternoon: "02", any: "04" }
    }.freeze

    ACRONYMS = { "obt" => "OBT", "obts" => "OBTs", "fb" => "FB" }.freeze
    FLAGS = { "Y" => true, "N" => false }.freeze

    module_function

    def encode(value, key = nil)
      case value
      when Hash then value.to_h { |k, v| [camelize(k), encode(v, k)] }
      when Array then value.map { |item| encode(item) }
      when true, false then FLAGS.key(value)
      when Date then value.strftime("%Y%m%d")
      else CODES.key?(key) ? code(key, CODES.fetch(key), value) : value
      end
    end

    def decode(value, key = nil)
      case value
      when Hash then value.to_h { |k, v| underscore(k).then { |name| [name, decode(v, name)] } }
      when Array then value.map { |item| decode(item) }
      when String then decode_string(value, key)
      else value
      end
    end

    # 字串視為原始代碼，直接放行。
    def code(name, table, value)
      return value if value.is_a?(String)

      table.fetch(value) { raise ArgumentError, "#{name} 不支援 #{value.inspect}，可用：#{table.keys} 或原始代碼字串" }
    end

    def decode_string(value, key)
      return CODES.fetch(key).key(value) || value if CODES.key?(key)

      case key
      when /\Ais_/ then FLAGS.fetch(value, value)
      when /_date_time\z/ then Time.strptime("#{value}+0800", "%Y%m%d%H%M%S%z")
      when /_date\z/ then Date.strptime(value, "%Y%m%d")
      else value
      end
    rescue ArgumentError # 含 Date::Error：格式不如預期就保留原值
      value
    end

    def camelize(key)
      key.to_s.split("_").map { |part| ACRONYMS[part] || part.capitalize }.join
    end

    def underscore(name)
      return :obts if name == "OBTs"

      name.gsub(/([A-Z])([A-Z][a-z])|([a-z\d])([A-Z])/, '\1\3_\2\4').downcase.to_sym
    end
  end
end
