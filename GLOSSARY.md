# ezcat

The language that T-Cat (黑貓宅急便, run by 統一速達) contract customers use when they create waybills, arrange pickups and track parcels through the waybill API (印單 API 平台).

## Language

### Documents

**Waybill (託運單)**:
The document under which T-Cat carries one parcel. T-Cat assigns it a number when it is created. What the spec calls "printing" a waybill actually creates it.
_Avoid_: label, shipment

**OBT Number (託運單號)**:
The 12-digit number T-Cat assigns to a waybill, and the only key for looking up its status.
_Avoid_: tracking number, shipment number

**Order (訂單)**:
An order in the customer's own system, identified by the customer's order ID. One picking waybill can cover several orders.
_Avoid_: using "order" to mean a waybill

**File No (檔案編號)**:
Identifies the waybill file produced by one creation request. It expires 24 hours after creation.

**Layout (版型)**:
The print format of a waybill file, such as A4 two-up, A4 three-up or thermal.
_Avoid_: print type (列印類別), which means who assigns the waybill number

### Kinds of waybill

**Home (宅配)**:
Delivered to the recipient's address, or to a T-Cat depot for the recipient to collect.

**Picking (撿貨明細)**:
A home waybill printed with a list of the items inside.

**Store (快速到店)**:
Delivered to a convenience store for collection. The spec abbreviates it as B2S.

**Return (逆物流)**:
A waybill for a parcel that T-Cat collects from the sender on a chosen date and brings back to the customer. The driver brings the printed waybill.
_Avoid_: 退貨, which as a delivery status means a parcel sent back because it could not be delivered

### Roles and operations

**Customer (契客)**:
The company that ships under a contract with T-Cat, identified by its customer ID. Not the consumer who receives the parcel.
_Avoid_: client, member

**Pickup (呼叫黑貓)**:
A request for a driver to collect parcels that already carry waybills, on the same day. Each address gets one a day.
_Avoid_: dispatch, scheduled pickup

**Post Number (黑貓郵號)**:
T-Cat's own delivery area code, unrelated to the national postal code. Waybills use its six-character form, such as `12334L`.
_Avoid_: postal code, zip code

**Thermosphere (溫層)**:
The temperature a parcel is carried at: ambient, refrigerated or frozen.

**Status (貨態)**:
T-Cat's record of where a waybill is in its delivery. Each status is in delivery, delivered, returned or an exception.
