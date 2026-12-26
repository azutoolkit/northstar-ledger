require "azu/env"
Azu::Env.load_all

require "azu"
require "azu/cql"
require "azu/joobq"
require "azu/runs"
# The layers, each after what it is made of. A file requires another one only if that has to be there first.
require "./initializers/**"
require "./db/schema"
require "./db/migrations/*"
require "./models/concerns/*"
require "./models/**"
require "./queries/**"
require "./ledger/*"
require "./services/concerns/*"
require "./services/security/*"
require "./services/**"
require "./db/grants"
require "./pdfs/*"
require "./mailers/*"
require "./jobs/*"
require "./worker"
require "./requests/**"
require "./responses/**"
require "./middleware/**"
require "./endpoints/concerns/*"
require "./endpoints/**"
require "./safety"

module Northstar
  VERSION = {{ `shards version #{__DIR__}`.chomp.stringify }}
  INFO    = Azu::OpenAPI::Info.new("Northstar Ledger", VERSION, "Books that agents prepare, people decide and PostgreSQL guards.")

  def self.app(sample : Bool) : Azu::App
    raise "NORTHSTAR_SAMPLE hands out access to anyone, so it cannot be on in production." if sample && Azu.strict_environment?
    app = Azu::App.default
    app.config.api_defaults!
    configure_auth(app.config)
    Doors::ShowEndpoint.sample = sample
    app.routes { post "/v1/sample", Samples::CreateEndpoint } if sample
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
