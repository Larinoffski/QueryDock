module ApplicationHelper
  ICONS = {
    dashboard: "M3 13h8V3H3v10Zm0 8h8v-6H3v6Zm10 0h8V11h-8v10Zm0-18v6h8V3h-8Z",
    key: "M21 2l-2 2m-7.6 7.6a5.5 5.5 0 1 1-7.8 7.8 5.5 5.5 0 0 1 7.8-7.8Zm0 0L15.5 7.5m0 0 3 3L22 7l-3-3m-3.5 3.5L19 4",
    play: "M5 3l14 9-14 9V3Z",
    card: "M3 7a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V7Zm0 3h18",
    list: "M8 6h13M8 12h13M8 18h13M3 6h.01M3 12h.01M3 18h.01",
    users: "M17 20v-2a4 4 0 0 0-4-4H7a4 4 0 0 0-4 4v2m18 0v-2a4 4 0 0 0-3-3.9M16 3.1a4 4 0 0 1 0 7.8M10 10a4 4 0 1 0 0-8 4 4 0 0 0 0 8Z",
    cog: "M12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6Zm7.4-3a7.4 7.4 0 0 0-.1-1.2l2-1.6-2-3.4-2.4 1a7.6 7.6 0 0 0-2-1.2L14.5 3h-4l-.4 2.6a7.6 7.6 0 0 0-2 1.2l-2.4-1-2 3.4 2 1.6a7.4 7.4 0 0 0 0 2.4l-2 1.6 2 3.4 2.4-1a7.6 7.6 0 0 0 2 1.2l.4 2.6h4l.4-2.6a7.6 7.6 0 0 0 2-1.2l2.4 1 2-3.4-2-1.6c.1-.4.1-.8.1-1.2Z",
    menu: "M4 6h16M4 12h16M4 18h16",
    close: "M6 6l12 12M18 6 6 18"
  }.freeze

  # Decorative outline icon (the label is always next to it).
  def icon(name, classes: "size-5")
    tag.svg(tag.path(d: ICONS.fetch(name), "stroke-linecap": "round", "stroke-linejoin": "round"),
      class: classes, viewBox: "0 0 24 24", fill: "none", stroke: "currentColor", "stroke-width": 1.75, "aria-hidden": true)
  end

  # Sidebar link; the current section is highlighted and marked with aria-current.
  def nav_item(label, path, icon_name)
    current = request.path == path || request.path.start_with?("#{path}/")
    link_to path, aria: { current: (current ? "page" : nil) },
      class: [ "group flex items-center gap-x-3 rounded-md px-3 py-2 text-sm font-medium",
               (current ? "bg-gray-100 text-indigo-600" : "text-gray-700 hover:bg-gray-50 hover:text-indigo-600") ] do
      icon(icon_name, classes: "size-5 shrink-0") + tag.span(label)
    end
  end

  # Subscribes the page to the organization's live stream for the signed-in member's role
  # (see OrganizationStreamChannel).
  def organization_stream_from(organization, topic)
    role = Current.membership.admin_or_owner? ? "admin" : "member"
    tag.turbo_cable_stream_source(channel: "OrganizationStreamChannel",
      "signed-stream-name": OrganizationStreamChannel.signed_name(organization, topic, I18n.locale, role:))
  end

  # Horizontal progress bar drawn as SVG (the CSP forbids inline style attributes).
  def progress_bar(value, max, label:)
    percent = max.to_i.positive? ? [ (value.to_f * 100 / max).round, 100 ].min : 0
    tone = percent >= 100 ? "fill-amber-500" : "fill-indigo-600"
    tag.div(role: "progressbar", aria: { label:, valuemin: 0, valuemax: 100, valuenow: percent }) do
      tag.svg(viewBox: "0 0 100 3", preserveAspectRatio: "none", class: "h-3 w-full overflow-hidden rounded-full", "aria-hidden": true) do
        tag.rect(width: 100, height: 3, class: "fill-gray-200") + tag.rect(width: percent, height: 3, class: tone)
      end
    end
  end

  def status_badge(text, tone)
    colors = { green: "bg-green-50 text-green-700 ring-green-600/20", red: "bg-red-50 text-red-700 ring-red-600/10",
               amber: "bg-amber-50 text-amber-800 ring-amber-600/20", gray: "bg-gray-50 text-gray-600 ring-gray-500/10" }
    tag.span(text, class: "inline-flex items-center rounded-md px-2 py-1 text-xs font-medium ring-1 ring-inset #{colors.fetch(tone)}")
  end

  # Roles a membership can be switched to by the signed-in member: admins cannot grant ownership.
  def role_options(membership)
    roles = Current.membership.owner? ? Membership::ROLES : Membership::ROLES - [ "owner" ]
    options_for_select(roles.map { |role| [ t("memberships.roles.#{role}"), role ] }, membership.role)
  end
end
