# frozen_string_literal: true

# 請求與回應依照規格書 v2.1.2 的電文範例，客戶資料已換成假的。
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

  describe "開立託運單" do
    let(:created) do
      { "PrintDateTime" => "20241202132624", "Orders" => [{ "OBTNumber" => "905071144220", "OrderId" => "SN1" }], "FileNo" => "F1" }
    end

    it "送出與規格 2.2.3 相同的電文" do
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

    it "回傳轉換後的資料" do
      reply("PrintOBT", created)

      expect(client.create_home_waybills([home_order], layout: :a4_2up)).to eq(
        srv_tran_id: "TN1", message: "執行成功", print_date_time: Time.new(2024, 12, 2, 13, 26, 24, "+08:00"),
        orders: [{ obt_number: "905071144220", order_id: "SN1" }], file_no: "F1"
      )
    end

    it "FileNo 放在 Orders 裡也找得到" do
      reply("PrintOBT", { "Orders" => [{ "OBTNumber" => "1", "FileNo" => "F2" }, { "OBTNumber" => "2" }] })
      expect(client.create_home_waybills([home_order], layout: :thermal)[:file_no]).to eq("F2")
    end

    it "回覆成功但沒有 Data 時不出錯" do
      reply("PrintOBT")
      expect(client.create_home_waybills([home_order], layout: :thermal)).to eq(srv_tran_id: "TN1", message: "執行成功", file_no: nil)
    end

    it "同一個版型在宅配與撿貨明細送出不同代碼" do
      reply("PrintOBT", created)
      reply("PrintOBTByPickingList", created)
      client.create_home_waybills([home_order], layout: :a4_3up)
      client.create_picking_waybills([picking_order], layout: :a4_3up)

      expect(sent("PrintOBT")["PrintOBTType"]).to eq("02")
      expect(sent("PrintOBTByPickingList")["PrintOBTType"]).to eq("01")
    end

    it "撿貨明細補齊空白欄位並保留填入的值" do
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

    it "到店單保留 FBName 的大小寫，且不補收件人手機" do
      reply("PrintOBTByB2S", created)
      client.create_store_waybills([{ receive_store_id: "188706", fb_name: "小明" }], layout: :thermal)

      body = sent("PrintOBTByB2S")
      expect(body["PrintOBTType"]).to eq("02")
      expect(body["Orders"].first).to include("ReceiveStoreId" => "188706", "FBName" => "小明", "IsCollection" => "N")
      expect(body["Orders"].first).not_to include("RecipientMobile")
    end

    it "不認得的 symbol 在本地就報錯，原始代碼則放行" do
      expect { client.create_home_waybills([home_order.merge(thermosphere: :freezing)], layout: :a4_2up) }
        .to raise_error(ArgumentError, "thermosphere 不支援 :freezing，可用：[:ambient, :refrigerated, :frozen] 或原始代碼字串")
      expect { client.create_store_waybills([], layout: :a4_2up) }.to raise_error(ArgumentError, /\Alayout 不支援 :a4_2up/)

      reply("PrintOBT", created)
      client.create_home_waybills([home_order.merge(thermosphere: "0003")], layout: "03")
      expect(sent("PrintOBT")).to include("PrintOBTType" => "03", "Orders" => [include("Thermosphere" => "0003")])
    end
  end

  describe "#download_waybills" do
    it "回傳檔案內容，並可指定託運單號" do
      stub_request(:post, url("DownloadOBT")).to_return(body: "%PDF-1.4\xFF".b, headers: { "Content-Type" => "application/pdf" })

      expect(client.download_waybills("F1", obt_numbers: ["630005960701"])).to eq("%PDF-1.4\xFF".b)
      expect(sent("DownloadOBT")).to include("FileNo" => "F1", "Orders" => [{ "OBTNumber" => "630005960701" }])
    end

    it "逾期時拋 ApiError" do
      reply("DownloadOBT", is_ok: "N", message: "執行失敗 -> 超過列印截止時間", status: 400)
      expect { client.download_waybills("F1") }.to raise_error(Ezcat::ApiError, /超過列印截止時間/) { |e|
        expect(e).to have_attributes(http_status: 400, srv_tran_id: "TN1", code: nil)
      }
    end

    it "沒有 Content-Type 時仍視為檔案" do
      stub_request(:post, url("DownloadOBT")).to_return(body: "%PDF")
      expect(client.download_waybills("F1")).to eq("%PDF")
    end

    it "不把 200 的 HTML 頁面當成檔案" do
      stub_request(:post, url("DownloadOBT")).to_return(body: "<html>維護中</html>", headers: { "Content-Type" => "text/HTML" })
      expect { client.download_waybills("F1") }.to raise_error(Ezcat::UnknownOutcomeError)
    end

    it "不把失敗狀態碼的內容當成檔案" do
      stub_request(:post, url("DownloadOBT")).to_return(status: 500, body: "x", headers: { "Content-Type" => "application/octet-stream" })
      expect { client.download_waybills("F1") }.to raise_error(Ezcat::UnknownOutcomeError)
    end

    it "200 卻回 JSON 時依內容判斷" do
      reply("DownloadOBT", is_ok: "N", message: "執行失敗 -> E071-查無託運單列印主檔資料。")
      expect { client.download_waybills("F1") }.to raise_error(Ezcat::ApiError) { |e| expect(e.code).to eq("E071") }

      reply("DownloadOBT")
      expect { client.download_waybills("F1") }.to raise_error(Ezcat::UnknownOutcomeError, "DownloadOBT 回覆成功但沒有檔案")
    end
  end

  describe "#post_numbers" do
    it "分出可配送、不可配送、查無郵號" do
      reply("ParsingAddress", { "Addresses" => [{ "Search" => "a", "PostNumber" => "12334L" },
                                                { "Search" => "b", "PostNumber" => "X" },
                                                { "Search" => "c", "PostNumber" => "" }, { "Search" => "d" }] })

      expect(client.post_numbers(%w[a b c d])[:addresses]).to eq(
        [{ search: "a", post_number: "12334L", status: :ok },
         { search: "b", post_number: nil, status: :undeliverable },
         { search: "c", post_number: nil, status: :not_found },
         { search: "d", post_number: nil, status: :not_found }]
      )
      expect(sent("ParsingAddress")).to include("PostType" => "03", "Addresses" => %w[a b c d].map { |search| { "Search" => search } })
    end

    it "單筆查無郵號時結果與多筆一致" do
      reply("ParsingAddress", is_ok: "N", message: "執行失敗 -> E068-【a】查無郵號。")
      expect(client.post_numbers(["a"])).to eq(
        srv_tran_id: "TN1", message: "執行失敗 -> E068-【a】查無郵號。", addresses: [{ search: "a", post_number: nil, status: :not_found }]
      )
    end

    it "多筆查詢回 E068 時不猜是哪一筆，照樣拋出" do
      reply("ParsingAddress", is_ok: "N", message: "執行失敗 -> E068-【a】查無郵號。")
      expect { client.post_numbers(%w[a b]) }.to raise_error(Ezcat::ApiError)
    end

    it "醫藥郵號同樣回傳六碼" do
      reply("ParsingMedicalLocation", { "Addresses" => [{ "Search" => "a", "PostNumber" => "11-123-34-L", "PostCodeName" => "A-11-B" },
                                                        { "Search" => "b", "PostNumber" => "", "PostCodeName" => "" }] })

      expect(client.medical_post_numbers(%w[a b])[:addresses]).to eq(
        [{ search: "a", post_number: "12334L", post_code_name: "A-11-B", status: :ok },
         { search: "b", post_number: nil, post_code_name: "", status: :not_found }]
      )
      expect(sent("ParsingMedicalLocation")["PostType"]).to eq("01")
    end

    it "其他失敗照樣拋出" do
      reply("ParsingAddress", is_ok: "N", message: "執行失敗 -> E015-授權碼資料不正確。")
      expect { client.post_numbers(["a"]) }.to raise_error(Ezcat::ApiError) { |e| expect(e.code).to eq("E015") }
    end
  end

  describe "#waybill_statuses" do
    it "附上貨態分類，代碼表沒有的為 nil" do
      history = [{ "StatusId" => "301", "CreateDateTime" => "20241206120440" }, { "StatusId" => "100", "CreateDateTime" => "" }]
      reply("OBTStatus", { "OBTs" => [{ "OBTNumber" => "904781120412", "StatusId" => "301", "StatusList" => history },
                                      { "OBTNumber" => "904781120434" }] })

      obt, bare = client.waybill_statuses(["904781120412"])[:obts]
      expect(bare).to eq(obt_number: "904781120434", state: nil)
      expect(obt[:state]).to eq(:delivered)
      expect(obt[:status_list]).to eq(
        [{ status_id: "301", create_date_time: Time.new(2024, 12, 6, 12, 4, 40, "+08:00"), state: :delivered },
         { status_id: "100", create_date_time: "", state: nil }]
      )
      expect(sent("OBTStatus")["OBTNumbers"]).to eq(["904781120412"])
    end

    it "查無貨態時回空陣列" do
      ["執行失敗 -> 貨態查詢，失敗。 原因：無貨態明細資訊!", "執行失敗 -> E077-查無貨態。"].each do |message|
        reply("OBTStatus", is_ok: "N", message:)
        expect(client.waybill_statuses(["1"])).to eq(srv_tran_id: "TN1", message:, obts: [])
      end
    end

    it "其他貨態查詢失敗照樣拋出" do
      reply("OBTStatus", is_ok: "N", message: "貨態查詢，失敗：Token 驗證失敗。")
      expect { client.waybill_statuses(["1"]) }.to raise_error(Ezcat::ApiError)
    end
  end

  describe "欄位名稱檢查" do
    let(:requests) do
      {
        "宅配" => -> { client.create_home_waybills([home_order, home_order.merge(is_freigth: true)], layout: :a4_2up) },
        "撿貨" => -> { client.create_picking_waybills([picking_order.merge(is_freigth: true)], layout: :a4_2up) },
        "到店" => -> { client.create_store_waybills([{ is_freigth: true }], layout: :thermal) },
        "新增逆物流" => -> { client.create_return({ is_freigth: true }) },
        "修改逆物流" => -> { client.update_return("1", { is_freigth: true }) },
        "呼叫黑貓" => -> { client.request_pickup({ is_freigth: true }) },
        "撿貨明細" => -> { client.create_picking_waybills([picking_order(is_freigth: true)], layout: :a4_2up) },
        "明細標題" => -> { client.create_picking_waybills([picking_order(title: { is_freigth: true })], layout: :a4_2up) },
        "明細資料" => -> { client.create_picking_waybills([picking_order(body: [{ is_freigth: true }])], layout: :a4_2up) },
        "明細頁尾" => -> { client.create_picking_waybills([picking_order(footer: { is_freigth: true })], layout: :a4_2up) }
      }
    end

    it "打錯的欄位在送出前就報錯" do
      requests.each do |name, request|
        expect(&request).to raise_error(ArgumentError, /:is_freigth/), name
      end
      expect(a_request(:any, /./)).not_to have_been_made
    end

    it "字串鍵也視為不認得，避免與預設值重複" do
      expect { client.request_pickup({ "memo" => "x" }) }.to raise_error(ArgumentError, /"memo"/)
    end

    it "錯誤訊息列出打錯的和可用的欄位" do
      expect { Ezcat::Fields.check({ x: 1, "y" => 2, memo: "" }, %i[memo amount]) }
        .to raise_error(ArgumentError, '不認得的欄位 :x、"y"，可用：:amount、:memo')
    end

    it "訂單編號在撿貨明細屬於明細資料，不屬於託運單" do
      expect { client.create_picking_waybills([picking_order.merge(order_id: "A")], layout: :a4_2up) }
        .to raise_error(ArgumentError, /:order_id/)
    end
  end

  describe "代碼對照" do
    it "與規格一致，且能轉回來" do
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

    it "接受 String 的子類別當原始代碼，例如 Rails 的 SafeBuffer" do
      expect(Ezcat::Codec.encode(Class.new(String).new("0009"), :thermosphere)).to eq("0009")
    end

    it "回應中不認得的值保留原樣" do
      expect(Ezcat::Codec.decode({ "Thermosphere" => "0009", "IsFreight" => "?", "TakeDate" => "無", "Count" => 1, "Memo" => nil }))
        .to eq(thermosphere: "0009", is_freight: "?", take_date: "無", count: 1, memo: nil)
    end

    it "長得像日期的訂單編號仍是字串" do
      expect(Ezcat::Codec.decode({ "OrderId" => "20241202" })).to eq(order_id: "20241202")
    end

    it "貨態依附錄一分類，拒收和地址不明屬於配送中" do
      expect(described_class::STATES.values_at("213", "215", "302", "183")).to eq(%i[in_delivery in_delivery returned exception])
    end
  end

  describe "逆物流與呼叫黑貓" do
    let(:stored) do
      { "OBTNumber" => "905071144492", "Thermosphere" => "0003", "Spec" => "0004", "SenderMobile" => "0912345678",
        "TakeDate" => "20241217", "DeliveryTime" => "02", "IsFreight" => "Y", "Status" => "01" }
    end

    it "查回來的訂單改完可以直接送回修改" do
      reply("ReserveQuery", { "Order" => stored })
      reply("ReserveEdit")
      order = client.find_return("905071144492")[:order]
      expect(order).to include(thermosphere: :frozen, spec: 150, take_date: Date.new(2024, 12, 17), is_freight: true)
      expect(sent("ReserveQuery")).to include("OBTNumber" => "905071144492")

      client.update_return("905071144492", order.merge(take_date: Date.new(2024, 12, 18)))
      expect(sent("ReserveEdit")).to include(
        "OBTNumber" => "905071144492",
        "Order" => stored.except("OBTNumber", "Status").merge("TakeDate" => "20241218")
      )
    end

    it "新增與刪除" do
      reply("ReserveAdd", { "Order" => { "OBTNumber" => "905071144492" } })
      reply("ReserveDelete")
      expect(client.create_return({ order_id: "SN1", take_date: Date.new(2024, 12, 16) })[:order]).to eq(obt_number: "905071144492")
      client.delete_return("905071144492")

      expect(sent("ReserveAdd")).to include("PrintType" => "01", "Order" => include("OBTNumber" => "", "IsFreight" => "N"))
      expect(sent("ReserveDelete")).to include("OBTNumber" => "905071144492")
    end

    it "呼叫黑貓時帶回司機到達說明，且不代填件數" do
      reply("Call", message: "司機將於 3 點後前往取件")
      expect(client.request_pickup(contact_name: "王小明", normal_quantity: 1)[:message]).to include("3 點後")
      expect(sent("Call")).to include("NormalQuantity" => 1, "IsTrolley" => "N").and(satisfy { |body| !body.key?("ColdQuantity") })
    end
  end

  describe "傳輸失敗" do
    it "連不上時拋 ConnectionError" do
      allow_any_instance_of(Net::HTTP).to receive(:start).and_raise(Errno::ECONNREFUSED)
      expect { client.find_return("1") }.to raise_error(
        Ezcat::ConnectionError, "無法連線到 egs.suda.com.tw:8443（Errno::ECONNREFUSED: Connection refused）"
      )
    end

    it "送出後逾時或斷線拋 UnknownOutcomeError，且只送一次" do
      [Net::ReadTimeout, EOFError, Errno::ECONNRESET].each do |error|
        WebMock.reset!
        stub_request(:post, url("PrintOBT")).to_raise(error)
        expect { client.create_home_waybills([home_order], layout: :a4_2up) }
          .to raise_error(Ezcat::UnknownOutcomeError, "已送出但沒有收到完整回應，請求可能已經生效（#{error}）")
        expect(a_request(:post, url("PrintOBT"))).to have_been_made.once
      end
    end

    it "回應無法解讀時不洩漏內容" do
      stub_request(:post, url("PrintOBT")).to_return(status: 200, body: "<html>王小明 0987654321</html>")
      expect { client.create_home_waybills([home_order], layout: :a4_2up) }.to raise_error(Ezcat::UnknownOutcomeError) { |e|
        expect(e.full_message).not_to match(/王小明|0987654321/)
        expect(e.cause).to be_nil
      }
    end

    it "無法解讀的回應，3xx 和 4xx 視為明確拒絕，其他視為結果不明" do
      [300, 499].each do |status|
        stub_request(:post, url("Call")).to_return(status:)
        expect { client.request_pickup({}) }.to raise_error(Ezcat::ApiError, "HTTP #{status}") { |e| expect(e.http_status).to eq(status) }
      end
      [299, 500].each do |status|
        stub_request(:post, url("Call")).to_return(status:)
        expect { client.request_pickup({}) }.to raise_error(Ezcat::UnknownOutcomeError, "HTTP #{status}，回應無法解讀，請求可能已經生效")
      end
    end

    it "回應是 JSON 但不是規格的格式時視為結果不明" do
      ["[1]", "{}", "null"].each do |body|
        stub_request(:post, url("Call")).to_return(body:)
        expect { client.request_pickup({}) }.to raise_error(Ezcat::UnknownOutcomeError)
      end
    end

    it "回應沒有內容時視為結果不明" do
      allow_any_instance_of(Net::HTTP).to receive(:request).and_return(instance_double(Net::HTTPResponse, code: "204", body: nil))
      expect { client.request_pickup({}) }.to raise_error(Ezcat::UnknownOutcomeError)
    end

    it "失敗回應缺少訊息時仍拋 ApiError" do
      stub_request(:post, url("Call")).to_return(body: '{"IsOK":"N"}')
      expect { client.request_pickup({}) }.to raise_error(Ezcat::ApiError, "") { |e|
        expect(e).to have_attributes(code: nil, srv_tran_id: nil, http_status: 200)
      }
    end
  end

  it "ApiError 只給訊息也能拋出，方便使用者在測試裡模擬" do
    expect { raise Ezcat::ApiError, "x" }.to raise_error(Ezcat::ApiError, "x") { |e| expect(e.http_status).to be_nil }
  end

  describe "設定" do
    it "沒指定環境、缺授權碼或非 https 時拒絕送出" do
      expect { described_class.new(environment: nil).find_return("1") }.to raise_error(Ezcat::ConfigurationError, /environment/)
      expect { described_class.new(environment: "staging").find_return("1") }
        .to raise_error(Ezcat::ConfigurationError, 'environment 須為 [:sandbox, :production] 之一（目前 "staging"）')
      expect { described_class.new(customer_token: nil).find_return("1") }.to raise_error(Ezcat::ConfigurationError, /customer_token/)
      expect { described_class.new(base_url: "http://example.com").find_return("1") }.to raise_error(Ezcat::ConfigurationError, /https/)
    end

    it "個別 client 覆寫不影響全域，數字代號轉成字串" do
      stub_request(:post, "https://api.suda.net.tw:9443/api/Egs/ReserveDelete").to_return(body: '{"IsOK":"Y"}')
      described_class.new(customer_id: 1_234_567_890, base_url: "https://api.suda.net.tw:9443/api/Egs/").delete_return("1")

      expect(a_request(:post, "https://api.suda.net.tw:9443/api/Egs/ReserveDelete")
        .with(body: hash_including("CustomerId" => "1234567890"))).to have_been_made
      expect(Ezcat.configuration.customer_id).to eq("1234567801")
    end

    it "逾時預設 120 秒，也可以覆寫" do
      reply("ReserveDelete")
      http = Net::HTTP.new("egs.suda.com.tw", 8443)
      allow(Net::HTTP).to receive(:new).and_return(http)

      client.delete_return("1")
      expect(http).to have_attributes(open_timeout: 120, read_timeout: 120, write_timeout: 120)
      described_class.new(timeout: 200).delete_return("1")
      expect(http.read_timeout).to eq(200)
    end

    it "環境可以用字串指定" do
      expect(Ezcat::Configuration.new.tap { |c| c.environment = "production" }.base_url).to eq("https://api.suda.com.tw/api/Egs")
    end

    it "inspect 不含授權碼" do
      expect(client.inspect).not_to include("abcd1234")
      expect(Ezcat.configuration.inspect).to eq('#<Ezcat::Configuration customer_id="1234567801" environment=:sandbox>')
    end
  end
end
