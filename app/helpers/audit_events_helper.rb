module AuditEventsHelper
  # [[label, action]] for the filter, from the translated labels in config/locales/audit_events.*.yml.
  def audit_action_options
    flatten_actions(I18n.t("audit_events.actions")).map { |action, label| [ label, action ] }.sort_by(&:first)
  end

  def audit_action_label(event)
    t("audit_events.actions.#{event.action}", default: event.action)
  end

  # "name: Production, prefix: sk_x" - a short, safe text from the metadata (escaped by the view).
  def audit_metadata_summary(event)
    event.metadata.first(5).map { |key, value| "#{key}: #{summarize_metadata(value)}" }.join(", ").truncate(140)
  end

  private
    def flatten_actions(tree, prefix = nil)
      tree.flat_map do |key, value|
        path = [ prefix, key ].compact.join(".")
        value.is_a?(Hash) ? flatten_actions(value, path) : [ [ path, value ] ]
      end
    end

    def summarize_metadata(value)
      case value
      when Hash then value.map { |key, inner| "#{key}=#{inner.is_a?(Array) ? inner.join("→") : inner}" }.join(" ")
      when Array then value.join(", ")
      else value.to_s
      end
    end
end
