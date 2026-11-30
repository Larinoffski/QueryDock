# Validated, normalized parameters of one search. Two requests that normalize to the same query
# share one cached SERP (ADR 0026).
module Serp
  class Query
    include ActiveModel::Model
    include ActiveModel::Attributes

    MAX_QUERY_LENGTH = 256
    PAGES = 1..10

    attribute :source, :string
    attribute :query, :string
    attribute :page, :integer, default: 1
    attribute :country, :string, default: "us"
    attribute :language, :string, default: "en"
    attribute :no_cache, :boolean, default: false

    # Control characters are checked on the raw value, before strip and squish would hide them.
    %i[source country language].each do |name|
      define_method("#{name}=") do |value|
        reject_control_characters(name, value)
        super(value&.strip&.downcase)
      end
    end

    def query=(value)
      reject_control_characters(:query, value)
      super(value&.squish)
    end

    # Strict: "1abc" and "2.7" are invalid, not 1 and 2 (0 fails the range check).
    def page=(value)
      super(value.is_a?(String) && !value.match?(/\A\d{1,9}\z/) ? 0 : value)
    end

    # Strict: only true/false/1/0 are accepted; anything else is reported as invalid.
    def no_cache=(value)
      @no_cache_invalid = value.is_a?(String) && !value.downcase.in?(%w[true false 1 0])
      super(@no_cache_invalid ? nil : value)
    end

    validate { @control_characters&.each { |name| errors.add(name, :invalid) } }
    validate { errors.add(:no_cache, :invalid) if @no_cache_invalid }
    validates :source, inclusion: { in: SOURCES }
    validates :query, presence: true, length: { maximum: MAX_QUERY_LENGTH }
    validates :page, inclusion: { in: PAGES }
    validates :country, format: { with: /\A[a-z]{2}\z/ }
    validates :language, format: { with: /\A[a-z]{2}(-[a-z]{2})?\z/ }

    # Blank optional parameters mean "default".
    def self.from_params(params)
      new(params.permit(*attribute_names).to_h.compact_blank)
    end

    def reject_control_characters(name, value)
      (@control_characters ||= []) << name if value.to_s.match?(/[[:cntrl:]]/)
    end
    private :reject_control_characters

    # The query text lowercased and squished: "Coffee  Beans " and "coffee beans" are one cache entry.
    def normalized_query
      query.to_s.downcase
    end

    def cache_key
      [ "serp", source, normalized_query, page, country, language ].join(":")
    end

    # Parameters echoed back to the client.
    def to_echo
      { source:, query:, page:, country:, language: }
    end
  end
end
