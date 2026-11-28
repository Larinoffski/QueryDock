# Validated, normalized parameters of one search. Two requests that normalize to the same query
# share one cached SERP (ADR 0027).
module Serp
  class Query
    include ActiveModel::Model
    include ActiveModel::Attributes

    MAX_QUERY_LENGTH = 256
    PAGES = 1..10

    attribute :engine, :string
    attribute :q, :string
    attribute :page, :integer, default: 1
    attribute :country, :string, default: "us"
    attribute :language, :string, default: "en"
    attribute :no_cache, :boolean, default: false

    %i[engine country language].each do |name|
      define_method("#{name}=") { |value| super(value&.strip&.downcase) }
    end

    def q=(value)
      super(value&.squish)
    end

    validates :engine, inclusion: { in: ENGINES }
    validates :q, presence: true, length: { maximum: MAX_QUERY_LENGTH }
    validates :page, inclusion: { in: PAGES }
    validates :country, format: { with: /\A[a-z]{2}\z/ }
    validates :language, format: { with: /\A[a-z]{2}(-[a-z]{2})?\z/ }

    # Blank optional parameters mean "default".
    def self.from_params(params)
      new(params.permit(*attribute_names).to_h.compact_blank)
    end

    # The query text lowercased and squished: "Coffee  Beans " and "coffee beans" are one cache entry.
    def normalized_q
      q.to_s.downcase
    end

    def cache_key
      [ "serp", engine, normalized_q, page, country, language ].join(":")
    end

    # Parameters echoed back to the client.
    def to_echo
      { engine:, q:, page:, country:, language: }
    end
  end
end
