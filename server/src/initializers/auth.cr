module Northstar
  # Who is asking, and what every route takes for granted.
  def self.configure_auth(config : Azu::Configuration) : Nil
    # What a route requires replaces these defaults, so every route says its role itself.
    config.auth.role_hierarchy "viewer", "bookkeeper", "owner"
    config.auth.authenticator = Azu::Auth::ProcAuthenticator.new { |context| SessionCookie.read(context.request).as(Azu::Auth::Principal?) }
    # Without this, Azu installs no role checks: only its own authenticators turn them on by themselves.
    config.auth.enabled = true
    # A cookie comes along with requests other sites cause. The header does not, and the origin gives them away.
    config.csrf_guard.enabled = true
    config.csrf_guard.check_origin = true
    Azu::Env.require_at_boot("NORTHSTAR_SECRET")
  end
end
