# frozen_string_literal: true

module Ezcat
  # The fields each request accepts, per the spec. T-Cat may not reject a misspelled field,
  # and the defaults filled in for the real one would hide the mistake.
  module Fields
    PARTIES = %i[
      recipient_name recipient_tel recipient_mobile sender_name sender_tel sender_mobile sender_zip_code sender_address
    ].freeze
    WAYBILL = [
      *PARTIES, :obt_number, :thermosphere, :spec, :receipt_location, :receipt_station_no, :recipient_address,
      :shipment_date, :delivery_date, :delivery_time, :is_freight, :is_collection, :collection_amount, :is_swipe,
      :is_mobile_pay, :is_declare, :declare_amount, :product_type_id, :product_name, :memo
    ].freeze

    HOME = [*WAYBILL, :order_id].freeze
    PICKING = [*WAYBILL, :detail].freeze
    STORE = [
      *PARTIES, :obt_number, :order_id, :thermosphere, :spec, :receive_store_id, :is_collection, :collection_amount, :fb_name, :memo
    ].freeze
    RETURN_EDIT = [
      *PARTIES, :order_id, :thermosphere, :spec, :recipient_address, :recipient_zip_code, :take_date, :delivery_time,
      :is_freight, :product_name, :memo
    ].freeze
    RETURN = [*RETURN_EDIT, :obt_number].freeze
    PICKUP = %i[
      customer_name contact_name contact_gender contact_tel_area contact_tel_number contact_tel_ext contact_mobile
      contact_address normal_quantity cold_quantity freeze_quantity is_contact is_trolley memo
    ].freeze

    DETAIL = %i[title body total_quantity total_amount footer].freeze
    TITLE = %i[column01 column02 column03 column04].freeze
    ITEM = [*TITLE, :order_id, :product_type_id, :product_name, :quantity, :price, :amount].freeze
    FOOTER = %i[row01 row02 row03 row04].freeze

    def self.check(given, allowed)
      unknown = given.keys - allowed
      return given if unknown.empty?

      raise ArgumentError, "unknown field #{unknown.map(&:inspect).join(", ")}; allowed: #{allowed.sort.map(&:inspect).join(", ")}"
    end
  end
end
