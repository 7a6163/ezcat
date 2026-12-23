# frozen_string_literal: true

require "json"
require "net/http"

module Ezcat
  class Client
    HOME_LAYOUTS = { a4_2up: "01", a4_3up: "02", thermal: "03" }.freeze
    PICKING_LAYOUTS = { a4_3up: "01", a4_2up: "02" }.freeze # per the spec: the reverse of HOME_LAYOUTS
    STORE_LAYOUTS = { a4_3up: "01", thermal: "02" }.freeze

    # T-Cat assigns the waybill number. The only print type the spec currently allows.
    PRINT_TYPE = "01"

    PHONES = { recipient_tel: "", recipient_mobile: "", sender_tel: "", sender_mobile: "" }.freeze
    HOME_DEFAULTS = {
      obt_number: "", **PHONES, is_freight: false, is_collection: false, collection_amount: 0,
      is_swipe: false, is_mobile_pay: false, is_declare: false, declare_amount: 0, memo: ""
    }.freeze
    # Store pickup requires a recipient mobile number, so it is not filled in.
    STORE_DEFAULTS = {
      obt_number: "", **PHONES.except(:recipient_mobile), is_collection: false, collection_amount: 0, memo: ""
    }.freeze
    RETURN_DEFAULTS = { obt_number: "", **PHONES, is_freight: false, memo: "" }.freeze
    # Quantities are not filled in: each address gets one call a day, and a forgotten
    # quantity sent as 0 would waste it.
    PICKUP_DEFAULTS = {
      customer_name: "", contact_tel_area: "", contact_tel_number: "", contact_tel_ext: "", contact_mobile: "",
      is_contact: false, is_trolley: false, memo: ""
    }.freeze
    COLUMNS = { column01: "", column02: "", column03: "", column04: "" }.freeze
    ROWS = { row01: "", row02: "", row03: "", row04: "" }.freeze

    # Appendix 1 of the spec, which counts refused (215) and address unknown (213) as in delivery.
    STATES = {
      in_delivery: %w[111 151 152 153 154 155 159 168 202 204 205 208 209 211 212 213 214 215 216 308 420],
      delivered: %w[301],
      returned: %w[161 302 303 305 309],
      exception: %w[183 184 185 186]
    }.flat_map { |state, ids| ids.map { |id| [id, state] } }.to_h.freeze

    NETWORK_ERRORS = [
      SystemCallError, SocketError, IOError, Timeout::Error, OpenSSL::SSL::SSLError,
      Net::ProtocolError, Net::HTTPBadResponse, Net::HTTPHeaderSyntaxError, Zlib::Error
    ].freeze

    # Accepts any Configuration setting; the rest come from Ezcat.configure.
    def initialize(**overrides)
      @configuration = Ezcat.configuration.dup
      overrides.each { |name, value| @configuration.public_send(:"#{name}=", value) }
    end

    def post_numbers(addresses, post_type: "03")
      find_post_numbers("ParsingAddress", addresses, post_type)
    end

    # The spec allows post types 01-03 but the sandbox only accepts 01, so take the last six characters here.
    def medical_post_numbers(addresses)
      result = find_post_numbers("ParsingMedicalLocation", addresses, "01")
      result[:addresses].each { |address| address[:post_number] = address[:post_number]&.delete("-")&.slice(-6..) }
      result
    end

    def create_home_waybills(orders, layout:)
      orders = orders.map { |order| HOME_DEFAULTS.merge(Fields.check(order, Fields::HOME)) }
      create_waybills("PrintOBT", orders, HOME_LAYOUTS, layout)
    end

    def create_picking_waybills(orders, layout:)
      orders = orders.map do |order|
        HOME_DEFAULTS.merge(Fields.check(order, Fields::PICKING), detail: fill_detail(order.fetch(:detail)))
      end
      create_waybills("PrintOBTByPickingList", orders, PICKING_LAYOUTS, layout)
    end

    def create_store_waybills(orders, layout:)
      orders = orders.map { |order| STORE_DEFAULTS.merge(Fields.check(order, Fields::STORE)) }
      create_waybills("PrintOBTByB2S", orders, STORE_LAYOUTS, layout)
    end

    # Returns the file content as a binary string. A file_no expires 24 hours after creation.
    def download_waybills(file_no, obt_numbers: nil)
      payload = { file_no: }
      payload[:orders] = obt_numbers.map { |obt_number| { obt_number: } } if obt_numbers
      response = post("DownloadOBT", payload)
      return response.body if response.is_a?(Net::HTTPOK) && !response["Content-Type"].to_s.match?(/json|html/i)

      parse(response)
      raise UnknownOutcomeError, "DownloadOBT reported success but returned no file"
    end

    def request_pickup(pickup)
      call("Call", PICKUP_DEFAULTS.merge(Fields.check(pickup, Fields::PICKUP)))
    end

    def create_return(order)
      call("ReserveAdd", print_type: PRINT_TYPE, order: RETURN_DEFAULTS.merge(Fields.check(order, Fields::RETURN)))
    end

    # No defaults here: they would blank out an omitted phone or memo. Pass the full order,
    # for example the one from find_return with your changes merged in.
    def update_return(obt_number, order)
      call("ReserveEdit", obt_number:, order: Fields.check(order.except(:obt_number, :status), Fields::RETURN_EDIT))
    end

    def delete_return(obt_number)
      call("ReserveDelete", obt_number:)
    end

    def find_return(obt_number)
      call("ReserveQuery", obt_number:)
    end

    def waybill_statuses(obt_numbers)
      result = call("OBTStatus", obt_numbers:)
      result[:obts].flat_map { |obt| [obt, *obt[:status_list]] }.each { |status| status[:state] = STATES[status[:status_id]] }
      result
    rescue ApiError => e
      raise unless e.message.match?(/無貨態明細資訊|查無貨態/)

      { srv_tran_id: e.srv_tran_id, message: e.message, obts: [] }
    end

    private

    def create_waybills(service, orders, layouts, layout)
      result = call(service, print_type: PRINT_TYPE, print_obt_type: Codec.code(:layout, layouts, layout), orders:)
      # The spec lists FileNo under Orders in its tables but shows it under Data in its examples.
      result[:file_no] ||= result.dig(:orders, 0, :file_no)
      result
    end

    def fill_detail(detail)
      Fields.check(detail, Fields::DETAIL).merge(
        title: COLUMNS.merge(Fields.check(detail[:title] || {}, Fields::TITLE)),
        body: detail.fetch(:body).map { |item| COLUMNS.merge(Fields.check(item, Fields::ITEM)) },
        footer: ROWS.merge(Fields.check(detail[:footer] || {}, Fields::FOOTER))
      )
    end

    # For an address with no post number, a multi-address lookup succeeds with an empty string
    # while a single-address lookup fails. Both become :not_found.
    def find_post_numbers(service, addresses, post_type)
      result = call(service, post_type:, addresses: addresses.map { |search| { search: } })
      result[:addresses].each do |address|
        address[:status] = { "X" => :undeliverable, "" => :not_found }.fetch(address[:post_number].to_s, :ok)
        address[:post_number] = nil unless address[:status] == :ok
      end
      result
    rescue ApiError => e
      raise unless addresses.one? && e.code == "E068"

      not_found = { search: addresses.first, post_number: nil, status: :not_found }
      { srv_tran_id: e.srv_tran_id, message: e.message, addresses: [not_found] }
    end

    def call(service, payload)
      parse(post(service, payload))
    end

    def parse(response)
      status = response.code.to_i
      body = parse_json(response.body)
      unless body.is_a?(Hash) && body.key?("IsOK")
        raise ApiError.new("HTTP #{status}", http_status: status) if status.between?(300, 499)

        raise UnknownOutcomeError, "HTTP #{status}: unreadable response; the request may have taken effect"
      end
      raise api_error(body, status) unless body["IsOK"] == "Y"

      { srv_tran_id: body["SrvTranId"], message: body["Message"], **Codec.decode(body["Data"] || {}) }
    end

    # Never let ParserError out: its message quotes the response body, which holds personal data.
    def parse_json(text)
      JSON.parse(text.to_s)
    rescue JSON::ParserError
      nil
    end

    def api_error(body, status)
      message = body["Message"].to_s
      code = message[/(?<![A-Za-z0-9])E\d{3}(?!\d)/]
      ApiError.new(message, code:, srv_tran_id: body["SrvTranId"], http_status: status)
    end

    def post(service, payload)
      uri = URI("#{@configuration.base_url.chomp("/")}/#{service}")
      request = Net::HTTP::Post.new(uri, "Content-Type" => "application/json; charset=utf-8")
      request.body = JSON.generate(Codec.encode({ **@configuration.credentials, **payload }))
      transmit(uri, request)
    end

    # Connecting and sending are separate steps, to tell "never sent" from "outcome unknown".
    def transmit(uri, request)
      http = connect(uri)
      http.request(request)
    rescue *NETWORK_ERRORS => e
      raise UnknownOutcomeError, "sent, but no complete response arrived; the request may have taken effect (#{e.class})"
    ensure
      http.finish if http&.started?
    end

    def connect(uri)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = true
      http.open_timeout = http.read_timeout = http.write_timeout = @configuration.timeout
      http.start
    rescue *NETWORK_ERRORS => e
      raise ConnectionError, "could not connect to #{uri.host}:#{uri.port} (#{e.class}: #{e.message})"
    end
  end
end
