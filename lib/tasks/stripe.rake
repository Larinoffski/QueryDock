namespace :stripe do
  desc "Send a signed Stripe event to the running app: stripe:event TYPE=<event type> ORG=<organization slug> [STATUS=<subscription status>] [URL=<webhook url>]"
  task event: :environment do
    slug = ENV["ORG"].presence or abort "ORG=<organization slug> is required"
    type = ENV["TYPE"].presence or abort "TYPE=<event type> is required, one of: #{StripeEventSimulator::TYPES.join(', ')}"
    organization = Organization.find_by(slug:) or abort "No organization with slug #{slug.inspect}"

    simulator = begin
      StripeEventSimulator.new(organization, type, status: ENV["STATUS"].presence)
    rescue ArgumentError, StripeEventSimulator::Refused => e
      abort e.message
    end
    response = simulator.deliver(url: ENV.fetch("URL", "http://app:3000/stripe/webhooks"))
    event = JSON.parse(simulator.payload)
    puts "Sent #{type} (#{event['id']}) for #{organization.name}: HTTP #{response.code}"
    abort "The app did not accept the event" unless response.is_a?(Net::HTTPSuccess)
  end
end
