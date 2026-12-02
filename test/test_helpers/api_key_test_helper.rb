# Plaintext tokens of the API key fixtures (only their digests are stored).
module ApiKeyTestHelper
  TOKENS = {
    acme: "sk_acmeAcme#{"1" * 32}",
    acme_revoked: "sk_revokedA#{"2" * 32}",
    globex: "sk_globexGx#{"3" * 32}",
    acme_no_scope: "sk_noscopeN#{"4" * 32}"
  }.freeze

  def bearer(name)
    { "Authorization" => "Bearer #{TOKENS.fetch(name)}" }
  end
end
