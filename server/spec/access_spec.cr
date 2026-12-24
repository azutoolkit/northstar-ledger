require "./spec_helper"

module Northstar::Specs
  describe "Access" do
    client = Azu::Testing::Client.new(APP, Northstar.handlers(APP))

    it "needs a token on every route but the public ones" do
      open = APP.router.registered_routes.reject(&.method.to_s.upcase.in?("HEAD", "OPTIONS")).reject { |route| route.path == "/v1/sample" }
      open.size.should eq 20
      open.each do |route|
        client.request(route.method.to_s.upcase, route.path.gsub(/:\w+/, "x"), json: {} of String => String).status_code.should eq 401
      end
    end

    it "says how it is and what it offers without one" do
      JSON.parse(client.get("/health").body).should eq({"status" => "ok"})
      JSON.parse(client.get("/v1/openapi.json").body)["paths"].size.should eq 21
    end

    it "refuses a token that is unknown or has expired" do
      company = Company.new
      client.get("/v1/books", headers: {"Authorization" => "Bearer nsl_nobody"}).status_code.should eq 401
      Specs.sql("UPDATE access_tokens SET expires_at = now() - interval '1 second' WHERE org_id = $1", company.org_id)
      client.get("/v1/books", headers: {"Authorization" => "Bearer #{company.tokens["elena"]}"}).status_code.should eq 401
    end

    it "does not let an agent decide" do
      company = Company.new
      token = Access.issue(company.org_id, "agent-payables")
      proposal = company.books["proposals"].as_a.find! { |each| each["status"] == "PENDING" }
      response = client.post("/v1/proposals/#{proposal["id"]}/approve", json: {revision: proposal["revision"]},
        headers: {"Authorization" => "Bearer #{token}", "Idempotency-Key" => "agent-key-1"})
      response.status_code.should eq 403
      company.books["proposals"].as_a.find!(&.["id"].== proposal["id"]).should eq proposal
    end

    it "keeps only the digest of a token" do
      company = Company.new
      digests = DATABASE.query.from(:access_tokens).select(:digest).where(org_id: company.org_id).all(as: String)
      digests.size.should eq 2
      company.tokens.values.each { |token| digests.should_not contain(token) }
    end

    it "does not hand out sample companies in production" do
      ENV["CRYSTAL_ENV"] = "production"
      expect_raises(Exception, /NORTHSTAR_SAMPLE/) { Northstar.app(sample: true) }
    ensure
      ENV["CRYSTAL_ENV"] = "test"
    end
  end
end
