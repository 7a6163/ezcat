# frozen_string_literal: true

# Requests and responses follow the examples in spec v2.1.2, with made-up customer data.
RSpec.describe Ezcat::Client do
  subject(:client) { described_class.new }

  def url(service) = "https://egs.suda.com.tw:8443/api/Egs/#{service}"

  def reply(service, data = nil, is_ok: "Y", message: "執行成功", status: 200)
    body = { "SrvTranId" => "TN1", "IsOK" => is_ok, "Message" => message, "Data" => data }
    stub_request(:post, url(service)).to_return(status:, body: JSON.generate(body), headers: { "Content-Type" => "application/json" })
  end

  def sent(service)
    body = nil
    expect(a_request(:post, url(service)).with { |request| body = JSON.parse(request.body) }).to have_been_made.once
    body
  end

  let(:home_order) do
    {
      order_id: "SN202412020001", thermosphere: :ambient, spec: 60, receipt_location: :home, receipt_station_no: "",
      recipient_name: "王小明", recipient_tel: "02-12345678", recipient_mobile: "0987654321",
      recipient_address: "台北市市府路 1 號",
      sender_name: "黑貓探險隊", sender_tel: "02-87654321", sender_mobile: "0912345678",
      sender_zip_code: "12334L", sender_address: "台北市重陽路 200 號",
      shipment_date: Date.new(2024, 12, 3), delivery_date: Date.new(2024, 12, 4), delivery_time: :any,
      product_type_id: "0001", product_name: "澎湖-XO 干貝醬", memo: "易碎品，請小心平放。"
    }
  end

  def picking_order(**detail)
    home_order.except(:order_id).merge(detail: { body: [{ order_id: "A" }], **detail })
  end

  describe "creating waybills" do
    let(:created) do
      { "PrintDateTime" => "20241202132624", "Orders" => [{ "OBTNumber" => "905071144220", "OrderId" => "SN1" }], "FileNo" => "F1" }
    end

    it "sends the request shown in spec 2.2.3" do
      reply("PrintOBT", created)
      client.create_home_waybills([home_order], layout: :a4_2up)

      expect(sent("PrintOBT")).to eq(
        "CustomerId" => "1234567801", "CustomerToken" => "abcd1234", "PrintType" => "01", "PrintOBTType" => "01",
        "Orders" => [{
          "OBTNumber" => "", "OrderId" => "SN202412020001", "Thermosphere" => "0001", "Spec" => "0001",
          "ReceiptLocation" => "01", "ReceiptStationNo" => "", "RecipientName" => "王小明",
          "RecipientTel" => "02-12345678", "RecipientMobile" => "0987654321", "RecipientAddress" => "台北市市府路 1 號",
          "SenderName" => "黑貓探險隊", "SenderTel" => "02-87654321", "SenderMobile" => "0912345678",
          "SenderZipCode" => "12334L", "SenderAddress" => "台北市重陽路 200 號", "ShipmentDate" => "20241203",
          "DeliveryDate" => "20241204", "DeliveryTime" => "04", "IsFreight" => "N", "IsCollection" => "N",
          "CollectionAmount" => 0, "IsSwipe" => "N", "IsMobilePay" => "N", "IsDeclare" => "N", "DeclareAmount" => 0,
          "ProductTypeId" => "0001", "ProductName" => "澎湖-XO 干貝醬", "Memo" => "易碎品，請小心平放。"
        }]
      )
    end

    it "returns converted data" do
      reply("PrintOBT", created)

      expect(client.create_home_waybills([home_order], layout: :a4_2up)).to eq(
        srv_tran_id: "TN1", message: "執行成功", print_date_time: Time.new(2024, 12, 2, 13, 26, 24, "+08:00"),
        orders: [{ obt_number: "905071144220", order_id: "SN1" }], file_no: "F1"
      )
    end

    it "finds FileNo inside Orders too" do
      reply("PrintOBT", { "Orders" => [{ "OBTNumber" => "1", "FileNo" => "F2" }] })
      expect(client.create_home_waybills([home_order], layout: :thermal)[:file_no]).to eq("F2")
    end

    it "sends a different code for the same layout on home and picking waybills" do
      reply("PrintOBT", created)
      reply("PrintOBTByPickingList", created)
      client.create_home_waybills([home_order], layout: :a4_3up)
      client.create_picking_waybills([picking_order], layout: :a4_3up)

      expect(sent("PrintOBT")["PrintOBTType"]).to eq("02")
      expect(sent("PrintOBTByPickingList")["PrintOBTType"]).to eq("01")
    end

    it "fills in blank picking detail fields and keeps the given ones" do
      reply("PrintOBTByPickingList", created)
      order = picking_order(title: { column01: "詳情" }, body: [{ order_id: "A", quantity: 1, column01: "牛乳" }], total_quantity: 1)
      client.create_picking_waybills([order], layout: :a4_2up)

      expect(sent("PrintOBTByPickingList").dig("Orders", 0, "Detail")).to eq(
        "Title" => { "Column01" => "詳情", "Column02" => "", "Column03" => "", "Column04" => "" },
        "Body" => [{ "Column01" => "牛乳", "Column02" => "", "Column03" => "", "Column04" => "", "OrderId" => "A", "Quantity" => 1 }],
        "TotalQuantity" => 1,
        "Footer" => { "Row01" => "", "Row02" => "", "Row03" => "", "Row04" => "" }
      )
    end

    it "keeps the casing of FBName and does not fill in the recipient mobile" do
      reply("PrintOBTByB2S", created)
      client.create_store_waybills([{ receive_store_id: "188706", fb_name: "小明" }], layout: :thermal)

      body = sent("PrintOBTByB2S")
      expect(body["PrintOBTType"]).to eq("02")
      expect(body["Orders"].first).to include("ReceiveStoreId" => "188706", "FBName" => "小明", "IsCollection" => "N")
      expect(body["Orders"].first).not_to include("RecipientMobile")
    end

    it "rejects unknown symbols locally and passes raw codes through" do
      expect { client.create_home_waybills([home_order.merge(thermosphere: :freezing)], layout: :a4_2up) }
        .to raise_error(ArgumentError, /thermosphere.*:freezing/)

      reply("PrintOBT", created)
      client.create_home_waybills([home_order.merge(thermosphere: "0003")], layout: "03")
      expect(sent("PrintOBT")).to include("PrintOBTType" => "03", "Orders" => [include("Thermosphere" => "0003")])
    end
  end

  describe "#download_waybills" do
    it "returns the file and can select waybills" do
      stub_request(:post, url("DownloadOBT")).to_return(body: "%PDF-1.4\xFF".b, headers: { "Content-Type" => "application/pdf" })

      expect(client.download_waybills("F1", obt_numbers: ["630005960701"])).to eq("%PDF-1.4\xFF".b)
      expect(sent("DownloadOBT")).to include("FileNo" => "F1", "Orders" => [{ "OBTNumber" => "630005960701" }])
    end

    it "raises ApiError when the file has expired" do
      reply("DownloadOBT", is_ok: "N", message: "執行失敗 -> 超過列印截止時間", status: 400)
      expect { client.download_waybills("F1") }.to raise_error(Ezcat::ApiError, /超過列印截止時間/) { |e|
        expect(e).to have_attributes(http_status: 400, srv_tran_id: "TN1", code: nil)
      }
    end

    it "does not mistake a 200 HTML page for the file" do
      stub_request(:post, url("DownloadOBT")).to_return(body: "<html>維護中</html>", headers: { "Content-Type" => "text/html" })
      expect { client.download_waybills("F1") }.to raise_error(Ezcat::UnknownOutcomeError)
    end
  end

  describe "#post_numbers" do
    it "tells deliverable, undeliverable and not found apart" do
      reply("ParsingAddress", { "Addresses" => [{ "Search" => "a", "PostNumber" => "12334L" },
                                                { "Search" => "b", "PostNumber" => "X" },
                                                { "Search" => "c", "PostNumber" => "" }] })

      expect(client.post_numbers(%w[a b c])[:addresses]).to eq(
        [{ search: "a", post_number: "12334L", status: :ok },
         { search: "b", post_number: nil, status: :undeliverable },
         { search: "c", post_number: nil, status: :not_found }]
      )
      expect(sent("ParsingAddress")).to include("PostType" => "03", "Addresses" => %w[a b c].map { |search| { "Search" => search } })
    end

    it "reports a single address not found the same way as several" do
      reply("ParsingAddress", is_ok: "N", message: "執行失敗 -> E068-【a】查無郵號。")
      expect(client.post_numbers(["a"])[:addresses]).to eq([{ search: "a", post_number: nil, status: :not_found }])
    end

    it "returns six characters for medical post numbers too" do
      reply("ParsingMedicalLocation", { "Addresses" => [{ "Search" => "a", "PostNumber" => "11-123-34-L", "PostCodeName" => "A-11-B" },
                                                        { "Search" => "b", "PostNumber" => "", "PostCodeName" => "" }] })

      expect(client.medical_post_numbers(%w[a b])[:addresses]).to eq(
        [{ search: "a", post_number: "12334L", post_code_name: "A-11-B", status: :ok },
         { search: "b", post_number: nil, post_code_name: "", status: :not_found }]
      )
      expect(sent("ParsingMedicalLocation")["PostType"]).to eq("01")
    end

    it "raises on any other failure" do
      reply("ParsingAddress", is_ok: "N", message: "執行失敗 -> E015-授權碼資料不正確。")
      expect { client.post_numbers(["a"]) }.to raise_error(Ezcat::ApiError) { |e| expect(e.code).to eq("E015") }
    end
  end

  describe "#waybill_statuses" do
    it "adds the state, or nil for a status missing from the spec" do
      history = [{ "StatusId" => "301", "CreateDateTime" => "20241206120440" }, { "StatusId" => "100", "CreateDateTime" => "" }]
      reply("OBTStatus", { "OBTs" => [{ "OBTNumber" => "904781120412", "StatusId" => "301", "StatusList" => history }] })

      obt = client.waybill_statuses(["904781120412"])[:obts].first
      expect(obt[:state]).to eq(:delivered)
      expect(obt[:status_list]).to eq(
        [{ status_id: "301", create_date_time: Time.new(2024, 12, 6, 12, 4, 40, "+08:00"), state: :delivered },
         { status_id: "100", create_date_time: "", state: nil }]
      )
      expect(sent("OBTStatus")["OBTNumbers"]).to eq(["904781120412"])
    end

    it "returns an empty array when there is no status yet" do
      reply("OBTStatus", is_ok: "N", message: "執行失敗 -> 貨態查詢，失敗。 原因：無貨態明細資訊!")
      expect(client.waybill_statuses(["1"])).to include(obts: [], srv_tran_id: "TN1")
    end

    it "raises on any other failure" do
      reply("OBTStatus", is_ok: "N", message: "貨態查詢，失敗：Token 驗證失敗。")
      expect { client.waybill_statuses(["1"]) }.to raise_error(Ezcat::ApiError)
    end
  end

  describe "field name check" do
    let(:requests) do
      {
        "home" => -> { client.create_home_waybills([home_order, home_order.merge(is_freigth: true)], layout: :a4_2up) },
        "picking" => -> { client.create_picking_waybills([picking_order.merge(is_freigth: true)], layout: :a4_2up) },
        "store" => -> { client.create_store_waybills([{ is_freigth: true }], layout: :thermal) },
        "create return" => -> { client.create_return({ is_freigth: true }) },
        "update return" => -> { client.update_return("1", { is_freigth: true }) },
        "pickup" => -> { client.request_pickup({ is_freigth: true }) },
        "picking detail" => -> { client.create_picking_waybills([picking_order(is_freigth: true)], layout: :a4_2up) },
        "detail title" => -> { client.create_picking_waybills([picking_order(title: { is_freigth: true })], layout: :a4_2up) },
        "detail body" => -> { client.create_picking_waybills([picking_order(body: [{ is_freigth: true }])], layout: :a4_2up) },
        "detail footer" => -> { client.create_picking_waybills([picking_order(footer: { is_freigth: true })], layout: :a4_2up) }
      }
    end

    it "rejects a misspelled field before sending" do
      requests.each do |name, request|
        expect(&request).to raise_error(ArgumentError, /:is_freigth/), name
      end
      expect(a_request(:any, /./)).not_to have_been_made
    end

    it "rejects string keys, which would duplicate the defaults" do
      expect { client.request_pickup({ "memo" => "x" }) }.to raise_error(ArgumentError, /"memo"/)
    end

    it "takes order_id on the items of a picking waybill, not on the waybill" do
      expect { client.create_picking_waybills([picking_order.merge(order_id: "A")], layout: :a4_2up) }
        .to raise_error(ArgumentError, /:order_id/)
    end
  end

  describe "codes" do
    it "match the spec and convert back" do
      {
        thermosphere: { ambient: "0001", refrigerated: "0002", frozen: "0003" },
        spec: { 60 => "0001", 90 => "0002", 120 => "0003", 150 => "0004" },
        receipt_location: { home: "01", depot: "02" },
        delivery_time: { morning: "01", afternoon: "02", any: "04" }
      }.each do |field, codes|
        codes.each do |value, code|
          expect(Ezcat::Codec.encode(value, field)).to eq(code)
          expect(Ezcat::Codec.decode(code, field)).to eq(value)
        end
      end
    end

    it "follow appendix 1, where refused and address unknown are in delivery" do
      expect(described_class::STATES.values_at("213", "215", "302", "183")).to eq(%i[in_delivery in_delivery returned exception])
    end
  end

  describe "returns and pickups" do
    let(:stored) do
      { "OBTNumber" => "905071144492", "Thermosphere" => "0003", "Spec" => "0004", "SenderMobile" => "0912345678",
        "TakeDate" => "20241217", "DeliveryTime" => "02", "IsFreight" => "Y", "Status" => "01" }
    end

    it "accepts a found order back as an update" do
      reply("ReserveQuery", { "Order" => stored })
      reply("ReserveEdit")
      order = client.find_return("905071144492")[:order]
      expect(order).to include(thermosphere: :frozen, spec: 150, take_date: Date.new(2024, 12, 17), is_freight: true)

      client.update_return("905071144492", order.merge(take_date: Date.new(2024, 12, 18)))
      expect(sent("ReserveEdit")).to include(
        "OBTNumber" => "905071144492",
        "Order" => stored.except("OBTNumber", "Status").merge("TakeDate" => "20241218")
      )
    end

    it "creates and deletes" do
      reply("ReserveAdd", { "Order" => { "OBTNumber" => "905071144492" } })
      reply("ReserveDelete")
      expect(client.create_return({ order_id: "SN1", take_date: Date.new(2024, 12, 16) })[:order]).to eq(obt_number: "905071144492")
      client.delete_return("905071144492")

      expect(sent("ReserveAdd")).to include("PrintType" => "01", "Order" => include("OBTNumber" => "", "IsFreight" => "N"))
      expect(sent("ReserveDelete")).to include("OBTNumber" => "905071144492")
    end

    it "returns the pickup message and does not fill in quantities" do
      reply("Call", message: "司機將於 3 點後前往取件")
      expect(client.request_pickup(contact_name: "王小明", normal_quantity: 1)[:message]).to include("3 點後")
      expect(sent("Call")).to include("NormalQuantity" => 1, "IsTrolley" => "N").and(satisfy { |body| !body.key?("ColdQuantity") })
    end
  end

  describe "transport failures" do
    it "raises ConnectionError when it cannot connect" do
      allow_any_instance_of(Net::HTTP).to receive(:start).and_raise(Errno::ECONNREFUSED)
      expect { client.find_return("1") }.to raise_error(Ezcat::ConnectionError)
    end

    it "raises UnknownOutcomeError on a timeout or disconnect after sending, and sends only once" do
      [Net::ReadTimeout, EOFError, Errno::ECONNRESET].each do |error|
        WebMock.reset!
        stub_request(:post, url("PrintOBT")).to_raise(error)
        expect { client.create_home_waybills([home_order], layout: :a4_2up) }.to raise_error(Ezcat::UnknownOutcomeError)
        expect(a_request(:post, url("PrintOBT"))).to have_been_made.once
      end
    end

    it "does not leak an unreadable response" do
      stub_request(:post, url("PrintOBT")).to_return(status: 200, body: "<html>王小明 0987654321</html>")
      expect { client.create_home_waybills([home_order], layout: :a4_2up) }.to raise_error(Ezcat::UnknownOutcomeError) { |e|
        expect(e.full_message).not_to match(/王小明|0987654321/)
        expect(e.cause).to be_nil
      }
    end

    it "treats 5xx as an unknown outcome and 4xx as a rejection" do
      stub_request(:post, url("Call")).to_return({ status: 502 }, { status: 403 })
      expect { client.request_pickup({}) }.to raise_error(Ezcat::UnknownOutcomeError)
      expect { client.request_pickup({}) }.to raise_error(Ezcat::ApiError) { |e| expect(e.http_status).to eq(403) }
    end
  end

  describe "configuration" do
    it "refuses to send without an environment, a token or https" do
      expect { described_class.new(environment: nil).find_return("1") }.to raise_error(Ezcat::ConfigurationError, /environment/)
      expect { described_class.new(environment: "staging").find_return("1") }.to raise_error(Ezcat::ConfigurationError, /environment/)
      expect { described_class.new(customer_token: nil).find_return("1") }.to raise_error(Ezcat::ConfigurationError, /customer_token/)
      expect { described_class.new(base_url: "http://example.com").find_return("1") }.to raise_error(Ezcat::ConfigurationError, /https/)
    end

    it "keeps client overrides out of the global configuration and sends a numeric ID as a string" do
      stub_request(:post, "https://api.suda.net.tw:9443/api/Egs/ReserveDelete").to_return(body: '{"IsOK":"Y"}')
      described_class.new(customer_id: 1_234_567_890, base_url: "https://api.suda.net.tw:9443/api/Egs/").delete_return("1")

      expect(a_request(:post, "https://api.suda.net.tw:9443/api/Egs/ReserveDelete")
        .with(body: hash_including("CustomerId" => "1234567890"))).to have_been_made
      expect(Ezcat.configuration.customer_id).to eq("1234567801")
    end

    it "times out after 120 seconds by default and can be overridden" do
      reply("ReserveDelete")
      http = Net::HTTP.new("egs.suda.com.tw", 8443)
      allow(Net::HTTP).to receive(:new).and_return(http)

      client.delete_return("1")
      expect(http).to have_attributes(open_timeout: 120, read_timeout: 120, write_timeout: 120)
      described_class.new(timeout: 200).delete_return("1")
      expect(http.read_timeout).to eq(200)
    end

    it "leaves the token out of inspect" do
      expect(client.inspect).not_to include("abcd1234")
    end
  end
end
