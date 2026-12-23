# ezcat

[English](README.md) | 繁體中文

[![codecov](https://codecov.io/gh/7a6163/ezcat/graph/badge.svg)](https://codecov.io/gh/7a6163/ezcat)

黑貓宅急便（統一速達）契約客戶「印單 API 平台」的 Ruby client，依規格書 v2.1.2 實作全部 12 支服務，執行時不依賴其他 gem。

> 非官方專案，與統一速達股份有限公司無關，也不是用來操作統一速達的 ezcat 印單軟體。

## 安裝

```ruby
gem "ezcat"
```

需要 Ruby 3.3 以上，以及契客代號和授權碼（在[契約客戶專區](https://www.takkyubin.com.tw/YMTContract/aspx/Login.aspx)的登入頁點「取得印單 API 授權碼」）。

## 設定

```ruby
Ezcat.configure do |c|
  c.customer_id    = "1234567801"
  c.customer_token = ENV["EZCAT_CUSTOMER_TOKEN"]
  c.environment    = :sandbox # 或 :production，沒有預設值，漏設會拋 ConfigurationError
end

client = Ezcat::Client.new
other  = Ezcat::Client.new(customer_id: "...", customer_token: "...") # 多組契客代號時個別覆寫
```

逾時預設 120 秒（規格要求的下限），可用 `c.timeout` 調整。要改用正式環境-2，設定 `c.base_url = "https://api.suda.net.tw:9443/api/Egs"`。

## 使用

參數和回傳值都是 symbol 鍵的 Hash，欄位名是規格書名稱的 snake_case（`OBTNumber` → `obt_number`）。回傳值一律附上 `srv_tran_id`（向黑貓查問題時使用）和 `message`。

### 查郵號

```ruby
client.post_numbers(["台北市重陽路 200 號"])[:addresses]
# => [{ search: "台北市重陽路 200 號", post_number: "12334L", status: :ok }]
```

`status` 是 `:ok`、`:undeliverable`（不可配送）或 `:not_found`（查無郵號），只有 `:ok` 才有 `post_number`，可以直接填進 `sender_zip_code`。醫藥郵號用 `medical_post_numbers`。

### 開立託運單

**呼叫後託運單就成立了，而且規格沒有提供註銷的 API。**

```ruby
result = client.create_home_waybills([{
  order_id: "SN202412020001",
  thermosphere: :frozen, spec: 60, receipt_location: :home,
  recipient_name: "王小明", recipient_mobile: "0987654321", recipient_address: "台北市市府路 1 號",
  sender_name: "黑貓探險隊", sender_mobile: "0912345678", sender_zip_code: "12334L", sender_address: "台北市重陽路 200 號",
  shipment_date: Date.new(2024, 12, 3), delivery_date: Date.new(2024, 12, 4), delivery_time: :any,
  product_type_id: "0001", product_name: "干貝醬"
}], layout: :a4_2up)

result[:orders] # => [{ obt_number: "905071144220", order_id: "SN202412020001" }]
File.binwrite("waybills.pdf", client.download_waybills(result[:file_no])) # 24 小時內有效
```

一次最多 100 筆。補印其中幾張用 `download_waybills(file_no, obt_numbers: [...])`。

| 方法 | 用途 | `layout` |
|---|---|---|
| `create_home_waybills` | 宅配 | `:a4_2up`、`:a4_3up`、`:thermal` |
| `create_picking_waybills` | 宅配附撿貨明細，每筆要有 `detail: { body: [...] }` | `:a4_2up`、`:a4_3up` |
| `create_store_waybills` | 快速到店 | `:a4_3up`、`:thermal` |

撿貨明細的 `order_id` 要放在 `detail[:body]` 的每筆明細裡，不是放在託運單上。

沒給的開關（到付、代收、刷卡、報值等）視為否，金額為 0，電話和備註為空白。日期、溫層、尺寸一定要自己給。欄位名稱打錯（例如 `is_freigth:`）或使用字串鍵時，會在送出前拋 `ArgumentError`。

| 欄位 | 可用值（也接受規格的原始代碼字串） |
|---|---|
| `thermosphere` | `:ambient`、`:refrigerated`、`:frozen` |
| `spec` | `60`、`90`、`120`、`150` |
| `delivery_time` | `:morning`（13 時前）、`:afternoon`（14–18 時）、`:any` |
| `receipt_location` | `:home`、`:depot` |
| `is_*` | `true`、`false` |
| `*_date` | `Date` |

### 呼叫黑貓

```ruby
client.request_pickup(contact_name: "王小明", contact_mobile: "0987654321", contact_address: "台北市市府路 1 號",
                      normal_quantity: 1, cold_quantity: 0, freeze_quantity: 0)[:message]
```

每個收貨點一天只能呼叫一次。

### 逆物流

```ruby
obt_number = client.create_return({ ... })[:order][:obt_number]

order = client.find_return(obt_number)[:order] # order[:status] 為 "99" 時已送出集貨，不能再改
client.update_return(obt_number, order.merge(take_date: Date.new(2024, 12, 18)))
client.delete_return(obt_number)
```

`update_return` 不補預設值，請像上面這樣先查再改，傳入完整的訂單。

### 查貨態

```ruby
client.waybill_statuses(["904781120412"])[:obts].each do |obt|
  obt[:state] # => :in_delivery、:delivered、:returned、:exception，代碼表沒有的為 nil
end
```

還沒有貨態時 `obts` 是空陣列。`state` 依照規格附錄一，其中「拒收」和「地址不明」屬於 `:in_delivery`，要分辨請看 `status_id`。

一次最多 10 筆。速達限制每天 3,000 次、同時 3 個查詢、同一單號 2 小時一次，gem 不會代為排程。

## 錯誤處理

所有例外都繼承 `Ezcat::Error`。

| 例外 | 意思 | 可以重送嗎 |
|---|---|---|
| `ApiError` | 黑貓明確回覆失敗，有 `code`（如 `"E068"`）、`srv_tran_id`、`http_status` | 修正後可以 |
| `ConnectionError` | 沒連上，請求沒有送出 | 可以 |
| `UnknownOutcomeError` | 已送出但結果不明，**單可能已經開了** | 先到契客專區確認 |
| `ConfigurationError` | 設定不完整 | 修正後可以 |

gem 不會自動重試，原因見 [ADR 0001](https://github.com/7a6163/ezcat/blob/main/docs/adr/0001-no-automatic-retry.md)。放進 Sidekiq 這類會自動重試的背景工作時，請務必攔下 `UnknownOutcomeError`。

`ApiError` 的訊息是黑貓的原文，可能含有地址。

## 尚未實測

查郵號和失敗訊息的格式已在測試環境確認。以下需要有效的契客帳號，目前只依照規格書實作：

- 開單、下載、呼叫黑貓、逆物流、貨態查詢的成功回應
- 一批訂單有一筆錯誤時，是整批失敗還是部分成立
- 同一個 `order_id` 重複送出時會不會被擋

## 開發

```bash
bundle install
bundle exec rake # 測試與 RuboCop
```
