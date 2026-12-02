# Hides tokens in request paths before they reach the logs: path segments after /invitations/ and
# /passwords/, and sensitive query parameters (same list as config.filter_parameters).
module SensitivePath
  TOKEN_PATH = %r{\A(/invitations/|/passwords/)[^/?]+}

  def self.filter(path)
    path, _, query = path.to_s.partition("?")
    path = path.sub(TOKEN_PATH, '\1[FILTERED]')
    return path if query.empty?

    filtered = parameter_filter.filter(Rack::Utils.parse_query(query))
    "#{path}?#{Rack::Utils.build_query(filtered)}"
  end

  def self.parameter_filter
    @parameter_filter ||= ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
  end
end
