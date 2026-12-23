# ezcat

English | [繁體中文](README.zh-TW.md)

[![codecov](https://codecov.io/gh/7a6163/ezcat/graph/badge.svg)](https://codecov.io/gh/7a6163/ezcat)

Ruby client for the waybill API (印單 API 平台) that T-Cat (黑貓宅急便, run by 統一速達) offers its contract customers. It covers all 12 services in spec v2.1.2 and has no runtime dependencies.

> Unofficial. Not affiliated with President Transnet Corp. (統一速達), and not a tool for driving its ezcat desktop software.

## Installation

```ruby
gem "ezcat"
```

You need Ruby 3.3 or later, a customer ID (契客代號) and a token (授權碼). To get the token, follow the 「取得印單 API 授權碼」 link on the [contract customer login page](https://www.takkyubin.com.tw/YMTContract/aspx/Login.aspx).

## Configuration

```ruby
Ezcat.configure do |c|
  c.customer_id    = "1234567801"
  c.customer_token = ENV["EZCAT_CUSTOMER_TOKEN"]
  c.environment    = :sandbox # or :production; there is no default, and leaving it out raises ConfigurationError
end

client = Ezcat::Client.new
other  = Ezcat::Client.new(customer_id: "...", customer_token: "...") # override per client for several accounts
```

The timeout defaults to 120 seconds, the minimum the spec asks for. Change it with `c.timeout`. To use the second production host, set `c.base_url = "https://api.suda.net.tw:9443/api/Egs"`.

## Usage

Arguments and results are hashes with symbol keys. Field names are the spec's names in snake_case (`OBTNumber` becomes `obt_number`). Every result includes `message` and `srv_tran_id`, the transaction number to quote when you contact T-Cat.

### Look up post numbers

```ruby
client.post_numbers(["台北市重陽路 200 號"])[:addresses]
# => [{ search: "台北市重陽路 200 號", post_number: "12334L", status: :ok }]
```

`status` is `:ok`, `:undeliverable` or `:not_found`. Only `:ok` comes with a `post_number`, which you can use as `sender_zip_code` as is. For medical deliveries, use `medical_post_numbers`.

### Create waybills

**This call creates real waybills, and the spec has no service for cancelling them.**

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
File.binwrite("waybills.pdf", client.download_waybills(result[:file_no])) # available for 24 hours
```

One call takes up to 100 orders. To reprint some of them, use `download_waybills(file_no, obt_numbers: [...])`.

| Method | Creates | `layout` |
|---|---|---|
| `create_home_waybills` | Home delivery (宅配) | `:a4_2up`, `:a4_3up`, `:thermal` |
| `create_picking_waybills` | Home delivery with an item list (撿貨明細); each order needs `detail: { body: [...] }` | `:a4_2up`, `:a4_3up` |
| `create_store_waybills` | Convenience store pickup (快速到店) | `:a4_3up`, `:thermal` |

On picking waybills, `order_id` goes on each item in `detail[:body]`, not on the waybill.

Flags you leave out (freight collect, cash on delivery, card payment, declared value and so on) are sent as no, amounts as 0, and phone numbers and memo as blank. You always have to give the dates, thermosphere and size. A misspelled field such as `is_freigth:`, or a string key, raises `ArgumentError` before anything is sent.

| Field | Values (raw code strings from the spec also work) |
|---|---|
| `thermosphere` | `:ambient`, `:refrigerated`, `:frozen` |
| `spec` (size in cm) | `60`, `90`, `120`, `150` |
| `delivery_time` | `:morning` (before 13:00), `:afternoon` (14:00–18:00), `:any` |
| `receipt_location` | `:home`, `:depot` |
| `is_*` | `true`, `false` |
| `*_date` | `Date` |

### Request a pickup

```ruby
client.request_pickup(contact_name: "王小明", contact_mobile: "0987654321", contact_address: "台北市市府路 1 號",
                      normal_quantity: 1, cold_quantity: 0, freeze_quantity: 0)[:message]
```

Each pickup address gets one call a day.

### Returns

```ruby
obt_number = client.create_return({ ... })[:order][:obt_number]

order = client.find_return(obt_number)[:order] # once order[:status] is "99" the return can no longer be changed
client.update_return(obt_number, order.merge(take_date: Date.new(2024, 12, 18)))
client.delete_return(obt_number)
```

`update_return` fills in no defaults, so pass the whole order: find it first and merge your changes, as above.

### Track deliveries

```ruby
client.waybill_statuses(["904781120412"])[:obts].each do |obt|
  obt[:state] # => :in_delivery, :delivered, :returned or :exception; nil for a status missing from the spec
end
```

`obts` is empty when there is no status yet. `state` follows appendix 1 of the spec, which counts refused (拒收) and address unknown (地址不明) as `:in_delivery`. Check `status_id` to tell them apart.

One call takes up to 10 numbers. T-Cat allows 3,000 lookups a day, 3 at a time, and one per number every 2 hours. The gem does not schedule around these limits.

## Errors

These all inherit from `Ezcat::Error`.

| Error | Meaning | Safe to resend? |
|---|---|---|
| `ApiError` | T-Cat reported a failure. Has `code` (such as `"E068"`), `srv_tran_id` and `http_status` | After fixing the cause |
| `ConnectionError` | Could not connect; the request was not sent | Yes |
| `UnknownOutcomeError` | Sent, but the outcome is unknown. **The waybill may already exist** | Check the customer portal first |
| `ConfigurationError` | The configuration is incomplete | After fixing it |

The gem never retries on its own ([ADR 0001](docs/adr/0001-no-automatic-retry.md), in Chinese, explains why). In a background job that retries on failure, such as Sidekiq, be sure to rescue `UnknownOutcomeError`.

`ApiError` messages are T-Cat's own text and can contain an address.

## Not tested against the live API yet

Post number lookups and the format of failure messages were checked against the sandbox. The following need a valid customer account and so far only follow the spec:

- Successful responses for creating and downloading waybills, pickups, returns and tracking
- Whether one bad order fails the whole batch or only itself
- Whether sending the same `order_id` twice is rejected

## Development

```bash
bundle install
bundle exec rake # specs and RuboCop
```
