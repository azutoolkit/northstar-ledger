require "azu/env"
Azu::Env.load_all

require "azu"
require "azu/cql"
require "azu/joobq"
require "azu/runs"
require "./db/schema"
require "./db/migrations/*"
require "./db/books"
require "./db/snapshot"
require "./db/ledger_check"
require "./db/accounts"
require "./db/companies"
require "./ledger/matching"
require "./work/worker"
require "./work/invoice_pdf"
require "./http/endpoints"
require "./http/reading_endpoints"
require "./http/document_endpoints"
require "./http/statement_endpoint"
require "./http/delivery_endpoints"
require "./http/opening_endpoints"
require "./http/session_endpoints"
require "./http/team_endpoints"
require "./http/sample_endpoint"
require "./safety"

module Northstar
  VERSION = {{ `shards version #{__DIR__}`.chomp.stringify }}
  INFO    = Azu::OpenAPI::Info.new("Northstar Ledger", VERSION, "Books that agents prepare, people decide and PostgreSQL guards.")

  def self.app(sample : Bool) : Azu::App
    raise "NORTHSTAR_SAMPLE hands out access to anyone, so it cannot be on in production." if sample && Azu.strict_environment?
    app = Azu::App.default
    app.config.api_defaults!
    # What a route requires replaces these defaults, so every route says its role itself.
    app.config.auth.role_hierarchy "viewer", "bookkeeper", "owner"
    app.config.auth.authenticator = Azu::Auth::ProcAuthenticator.new { |context| Http::SessionCookie.read(context.request).as(Azu::Auth::Principal?) }
    # Without this, Azu installs no role checks: only its own authenticators turn them on by themselves.
    app.config.auth.enabled = true
    # A cookie comes along with requests other sites cause. The header does not, and the origin gives them away.
    app.config.csrf_guard.enabled = true
    app.config.csrf_guard.check_origin = true
    Azu::Env.require_at_boot("NORTHSTAR_SECRET")
    Http::ShowDoorEndpoint.sample = sample
    app.routes { post "/v1/sample", Http::StartSampleEndpoint } if sample
    app
  end

  # Health and the API description answer before anybody has to say who they are.
  def self.handlers(app : Azu::App) : Array(HTTP::Handler)
    app.default_handlers([
      Azu::Handler::HealthCheck.new(checks: {"database" => -> { DATABASE.with_connection(&.scalar("SELECT 1")) == 1 }}),
      Azu::OpenAPI::Handler.new(app, info: INFO, path: "/v1/openapi.json"),
      Azu::Handler::Authentication.new(app.config),
    ] of HTTP::Handler)
  end
end
