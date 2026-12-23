# frozen_string_literal: true

require "json"
require "net/http"

module Ezcat
  class Client
    HOME_LAYOUTS = { a4_2up: "01", a4_3up: "02", thermal: "03" }.freeze
    PICKING_LAYOUTS = { a4_3up: "01", a4_2up: "02" }.freeze # 規格如此：代碼與宅配相反
    STORE_LAYOUTS = { a4_3up: "01", thermal: "02" }.freeze

    # 由速達配號，是規格目前唯一允許的列印類別。
    PRINT_TYPE = "01"

    PHONES = { recipient_tel: "", recipient_mobile: "", sender_tel: "", sender_mobile: "" }.freeze
    HOME_DEFAULTS = {
      obt_number: "", **PHONES, is_freight: false, is_collection: false, collection_amount: 0,
      is_swipe: false, is_mobile_pay: false, is_declare: false, declare_amount: 0, memo: ""
    }.freeze
    # 到店必須有收件人手機，所以不補。
    STORE_DEFAULTS = {
      obt_number: "", **PHONES.except(:recipient_mobile), is_collection: false, collection_amount: 0, memo: ""
    }.freeze
    RETURN_DEFAULTS = { obt_number: "", **PHONES, is_freight: false, memo: "" }.freeze
    # 不補件數：每個收貨點一天只能呼叫一次，漏填變成 0 件會浪費掉。
    PICKUP_DEFAULTS = {
      customer_name: "", contact_tel_area: "", contact_tel_number: "", contact_tel_ext: "", contact_mobile: "",
      is_contact: false, is_trolley: false, memo: ""
    }.freeze
    COLUMNS = { column01: "", column02: "", column03: "", column04: "" }.freeze
    ROWS = { row01: "", row02: "", row03: "", row04: "" }.freeze

    # 規格附錄一的「狀態定義」，包含把拒收(215)、地址不明(213)列為配送中。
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

    # 可覆寫 Configuration 的任何設定，沒給的沿用 Ezcat.configure。
    def initialize(**overrides)
      @configuration = Ezcat.configuration.dup
      overrides.each { |name, value| @configuration.public_send(:"#{name}=", value) }
    end

    def post_numbers(addresses, post_type: "03")
      find_post_numbers("ParsingAddress", addresses, post_type)
    end

    # 規格寫可用 01～03，但測試環境只接受 01，所以在這裡取後六碼。
    def medical_post_numbers(addresses)
      result = find_post_numbers("ParsingMedicalLocation", addresses, "01")
      result.fetch(:addresses).each { |address| address[:post_number] = address.fetch(:post_number)&.delete("-")&.slice(-6..) }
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

    # 回傳檔案內容（二進位字串）。檔案編號在開單後 24 小時失效。
    def download_waybills(file_no, obt_numbers: nil)
      payload = { file_no: }
      payload[:orders] = obt_numbers.map { |obt_number| { obt_number: } } if obt_numbers
      response = post("DownloadOBT", payload)
      return response.body if response.code == "200" && !response["Content-Type"].to_s.match?(/json|html/i)

      parse(response)
      raise UnknownOutcomeError, "DownloadOBT 回覆成功但沒有檔案"
    end

    def request_pickup(pickup)
      call("Call", PICKUP_DEFAULTS.merge(Fields.check(pickup, Fields::PICKUP)))
    end

    def create_return(order)
      call("ReserveAdd", print_type: PRINT_TYPE, order: RETURN_DEFAULTS.merge(Fields.check(order, Fields::RETURN)))
    end

    # 不補預設值，否則漏填的電話或備註會被清空。可傳入 find_return 的 order 改完的結果。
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
      result.fetch(:obts).flat_map { |obt| [obt, *obt[:status_list]] }.each { |status| status[:state] = STATES[status[:status_id]] }
      result
    rescue ApiError => e
      raise unless e.message.match?(/無貨態明細資訊|查無貨態/)

      { srv_tran_id: e.srv_tran_id, message: e.message, obts: [] }
    end

    private

    def create_waybills(service, orders, layouts, layout)
      result = call(service, print_type: PRINT_TYPE, print_obt_type: Codec.code(:layout, layouts, layout), orders:)
      # 規格表格把 FileNo 列在 Orders 裡，範例卻在 Data 下。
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

    # 查無郵號：多筆時回成功加空字串，單筆時卻回失敗，這裡統一成 :not_found。
    def find_post_numbers(service, addresses, post_type)
      result = call(service, post_type:, addresses: addresses.map { |search| { search: } })
      result.fetch(:addresses).each do |address|
        post_number = address[:post_number].to_s
        status = { "X" => :undeliverable, "" => :not_found }.fetch(post_number, :ok)
        address.merge!(status:, post_number: (post_number if status == :ok))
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
      status = Integer(response.code)
      body = parse_json(response.body)
      unless body&.key?("IsOK")
        raise ApiError.new("HTTP #{status}", http_status: status) if status.between?(300, 499)

        raise UnknownOutcomeError, "HTTP #{status}，回應無法解讀，請求可能已經生效"
      end
      raise api_error(body, status) unless body.fetch("IsOK") == "Y"

      { srv_tran_id: body["SrvTranId"], message: body["Message"] }.merge(Codec.decode(body["Data"] || {}))
    end

    # 不往外拋 ParserError：它的訊息會夾帶回應內容（個資）。
    def parse_json(text)
      Hash.try_convert(JSON.parse(text.to_s))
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

    # 連線和送出分開處理，才分得出請求「確定沒送出」還是「結果不明」。
    def transmit(uri, request)
      http = connect(uri)
      http.request(request)
    rescue *NETWORK_ERRORS => e
      raise UnknownOutcomeError, "已送出但沒有收到完整回應，請求可能已經生效（#{e.class}）"
    ensure
      http&.finish
    end

    def connect(uri)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = true
      http.open_timeout = http.read_timeout = http.write_timeout = @configuration.timeout
      http.start
    rescue *NETWORK_ERRORS => e
      raise ConnectionError, "無法連線到 #{uri.host}:#{uri.port}（#{e.class}: #{e}）"
    end
  end
end
