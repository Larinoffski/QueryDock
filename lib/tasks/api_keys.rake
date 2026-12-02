namespace :api_keys do
  desc "Create an API key and print its plaintext once: api_keys:create ORG=<organization slug> [NAME=<key name>]"
  task create: :environment do
    slug = ENV["ORG"].presence or abort "ORG=<organization slug> is required"
    organization = Organization.find_by(slug:) or abort "No organization with slug #{slug.inspect}"

    key = ApiKey.issue!(organization:, name: ENV["NAME"].presence || "CLI key")
    warn "Created API key #{key.name.inspect} (#{key.prefix}...) for #{organization.name}. The key is shown once:"
    puts key.plaintext
  end
end
