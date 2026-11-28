require "net/http"

# Local stand-in for Stripe's webhook delivery (ADR 0032): stripe-mock is stateless and sends no
# events, so this builds a realistic event for an organization, signs it exactly as Stripe does and
# POSTs it to the running app. Used by `make stripe-event` (lib/tasks/stripe.rake).
class StripeEventSimulator
  TYPES = %w[
    checkout.session.completed customer.subscription.created customer.subscription.updated
    customer.subscription.deleted invoice.paid invoice.payment_failed
  ].freeze

  # Raised outside development and test, or when Stripe is anything but the local stripe-mock.
  class Refused < StandardError; end

  attr_reader :organization, :type, :status

  def initialize(organization, type, status: nil, now: Time.current)
    # Signed with the webhook secret: against a real secret this would forge Stripe events.
    raise Refused, "the simulator runs only in development and test" unless Rails.env.local?
    raise Refused, "the simulator runs only against stripe-mock (STRIPE_API_BASE)" unless URI(ENV.fetch("STRIPE_API_BASE")).host == "stripe-mock"
    raise ArgumentError, "unknown event type #{type.inspect}, use one of: #{TYPES.join(', ')}" unless TYPES.include?(type)

    @organization = organization
    @type = type
    @status = status
    @now = now
  end

  def customer_id = organization.stripe_customer_id || "cus_sim_#{organization.id}"

  def subscription_id = organization.stripe_subscription_id || "sub_sim_#{organization.id}"

  def event
    { "id" => "evt_sim_#{SecureRandom.hex(10)}", "object" => "event", "api_version" => Stripe::ApiVersion::CURRENT,
      "created" => @now.to_i, "livemode" => false, "pending_webhooks" => 1, "type" => type,
      "data" => { "object" => data_object } }
  end

  def payload = @payload ||= JSON.generate(event)

  def signature_header(secret: ENV.fetch("STRIPE_WEBHOOK_SECRET"))
    "t=#{@now.to_i},v1=#{Stripe::Webhook::Signature.compute_signature(@now, payload, secret)}"
  end

  # POSTs the signed event; `url` is the webhook endpoint of the running app and `host` the Host
  # header it accepts (the first of APP_HOSTS). Returns the response.
  def deliver(url:, host: ENV.fetch("APP_HOSTS").split(",").first.strip)
    uri = URI(url)
    request = Net::HTTP::Post.new(uri, "Content-Type" => "application/json", "Stripe-Signature" => signature_header, "Host" => host)
    request.body = payload
    Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https") { |http| http.request(request) }
  end

  private
    def data_object
      case type
      when "checkout.session.completed" then checkout_session
      when /\Acustomer\.subscription\./ then subscription
      else invoice
      end
    end

    def checkout_session
      { "id" => "cs_sim_#{SecureRandom.hex(8)}", "object" => "checkout.session", "mode" => "subscription",
        "client_reference_id" => organization.id.to_s, "customer" => customer_id, "subscription" => subscription_id,
        "payment_status" => "paid", "status" => "complete", "amount_total" => 4900, "currency" => "usd" }
    end

    def subscription
      { "id" => subscription_id, "object" => "subscription", "customer" => customer_id,
        "status" => status || (type.end_with?("deleted") ? "canceled" : "active"),
        "metadata" => { "organization_id" => organization.id.to_s },
        "items" => { "object" => "list", "data" => [ { "id" => "si_sim", "current_period_end" => 30.days.since(@now).to_i } ] } }
    end

    def invoice
      { "id" => "in_sim_#{SecureRandom.hex(8)}", "object" => "invoice", "customer" => customer_id,
        "amount_paid" => (type == "invoice.paid" ? 4900 : 0), "amount_due" => 4900, "currency" => "usd",
        "parent" => { "type" => "subscription_details", "subscription_details" => { "subscription" => subscription_id } } }
    end
end
