require "json"
require "db"

module Northstar
  # A whole number of cents.
  alias Cents = Int64

  # A calendar date, at midnight UTC.
  alias Day = Time

  module Dates
    WIRE = Time::Format.new("%F", Time::Location::UTC)

    def self.of(instant : Time) : Day
      instant.to_utc.at_beginning_of_day
    end
  end

  # Reads a JSONB column as `T`.
  module JsonColumn(T)
    def self.from_rs(rs : DB::ResultSet) : T
      {% if T.nilable? %}
        rs.read(JSON::Any?).try { |document| T.from_json(document.to_json) }
      {% else %}
        T.from_json(rs.read(JSON::Any).to_json)
      {% end %}
    end
  end

  # Reads a text column as the enum `E`, whose members are written `LIKE_THIS` everywhere.
  module EnumColumn(E)
    def self.from_rs(rs : DB::ResultSet) : E
      E.parse(rs.read(String))
    end

    def self.from_json(pull : JSON::PullParser) : E
      E.parse(pull.read_string)
    end

    def self.to_json(value : E, json : JSON::Builder) : Nil
      json.string(value.to_s)
    end
  end

  module OptionalEnumColumn(E)
    def self.from_rs(rs : DB::ResultSet) : E?
      rs.read(String?).try { |name| E.parse(name) }
    end
  end

  # Commands are JSON. Azu can read a form too, and there a nested value is its JSON text.
  module JsonText
    def from_www_form(value : String) : self
      from_json(value)
    end

    def from_www_form(params : URI::Params, name : String) : self?
      params[name]?.try { |value| from_json(value) }
    end
  end

  COLUMN_TYPES = %w[String Int32 Int64 Bool Time]
  ENUMS        = %w[AccountPurpose SourceType PeriodStatus ProposalStatus ProposalKind InvoiceState DocumentStatus AccessLevel LinkKind PayoutStatus MovementKind ConnectionStatus CheckoutStatus ExportStatus SalesDocumentStatus AccountKind VendorAccountStatus PaymentWay PaymentRunStatus PaymentItemStatus TaxForm TaxNumberKind Rhythm]

  # Defines an immutable struct with one spelling per place: `vendor_id` here and in the database, `vendorId` in JSON.
  # Cents are kept in `<name>_cents`, dates are written `2026-12-24`, and any other type is a JSONB column, or comes
  # from a table of its own when the field has a default.
  macro value(name, *fields, &block)
    struct {{ name }}
      include JSON::Serializable
      include DB::Serializable
      include DB::Serializable::NonStrict
      extend Northstar::JsonText

      {% for field in fields %}
        {% type = field.type.stringify.gsub(/ \| ::Nil$/, "") %}
        {% optional = type != field.type.stringify %}
        {% key = field.var.stringify.camelcase(lower: true) %}
        {% if type == "Cents" %}
          @[JSON::Field(key: {{ key }})]
          @[DB::Field(key: {{ "#{field.var}_cents" }})]
        {% elsif type == "Day" %}
          @[JSON::Field(key: {{ key }}, converter: Northstar::Dates::WIRE)]
          @[DB::Field(key: {{ field.var.stringify == "on" ? "on_date" : field.var.stringify }})]
        {% elsif ENUMS.includes?(type) %}
          @[JSON::Field(key: {{ key }}, converter: Northstar::EnumColumn(Northstar::{{ type.id }}))]
          @[DB::Field(converter: Northstar::{{ (optional ? "OptionalEnumColumn" : "EnumColumn").id }}(Northstar::{{ type.id }}))]
        {% elsif COLUMN_TYPES.includes?(type) %}
          @[JSON::Field(key: {{ key }}{% if optional && type == "Int32" && field.value.is_a?(Nop) %}, emit_null: true{% end %})]
        {% else %}
          # An alias, because the annotation is read where the type's own names are not known.
          alias {{ field.var.stringify.camelcase.id }}Column = Northstar::JsonColumn({{ field.type }})
          @[JSON::Field(key: {{ key }})]
          @[DB::Field(converter: Northstar::{{ name }}::{{ field.var.stringify.camelcase.id }}Column)]
        {% end %}
        getter {{ field }}
      {% end %}

      def initialize(*, {{ fields.map { |field| "@#{field}".id }.splat }})
      end

      def copy_with(*, {{ fields.map { |field| "#{field.var} _#{field.var} = @#{field.var}".id }.splat }}) : self
        self.class.new({{ fields.map { |field| "#{field.var}: _#{field.var}".id }.splat }})
      end

      {{ block.body if block }}
    end
  end
end
