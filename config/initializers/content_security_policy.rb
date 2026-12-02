# Content security policy with per-request nonces. Compatible with importmap (nonced inline
# importmap and module scripts), Turbo (nonced progress bar style) and Tailwind (own stylesheet).
Rails.application.configure do
  config.content_security_policy do |policy|
    policy.default_src :self
    policy.font_src    :self, :data
    policy.img_src     :self, :data
    policy.object_src  :none
    policy.base_uri    :self
    # Checkout and the Customer Portal are Stripe-hosted: the redirect after our form POST goes there.
    policy.form_action :self, "https://checkout.stripe.com", "https://billing.stripe.com"
    policy.frame_ancestors :none
    policy.connect_src :self, *(Rails.env.development? ? [ "ws:", "wss:" ] : [ "wss:" ])
    policy.script_src  :self
    policy.style_src   :self
  end

  config.content_security_policy_nonce_generator = ->(_request) { SecureRandom.base64(16) }
  config.content_security_policy_nonce_directives = %w[script-src style-src]
  config.content_security_policy_nonce_auto = true

  # Development tools (Bullet footer, web-console) inject inline code: report, do not block.
  config.content_security_policy_report_only = Rails.env.development?
end
