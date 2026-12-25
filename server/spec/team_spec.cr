require "./spec_helper"
require "./support/office"

module Northstar::Specs
  private def self.owner_of(office : Office) : Visitor
    Visitor.new.tap(&.sign_in(office.email))
  end

  private def self.mails(office : Office) : Int64
    DATABASE.with_connection(&.query_one("SELECT COUNT(*) FROM job_outbox WHERE kind = 'mail' AND org_id = $1", office.org_id, as: Int64))
  end

  # A bill that needs two approvals.
  private def self.propose(books : Books) : Proposal
    vendor = Vendor.new(id: "vendor-mill", name: "Mill", bank_last4: "1111")
    books.add_vendor(vendor)
    today = books.now.at_beginning_of_day
    Proposal.new(
      id: "bill-mill", vendor_id: vendor.id, bill_number: "M-1", bill_date: today, amount: 20_000_00_i64, account: "5050", posting_date: today,
      due_date: today, summary: "A mill", rationale: "", received_at: books.now, document: Document.new(name: "mill.pdf", lines: [] of DocumentLine, file_id: nil),
      bank_last4: "2222", purchase_order: nil, status: ProposalStatus::PENDING, bank_verified_by: nil, rejection: nil, decided_at: nil, bill_id: nil, revision: 1,
    ).tap { |proposal| books.add_proposal(proposal) }
  end

  describe People::CreateService do
    it "lets an owner rename the company, and nobody else" do
      office = Office.new
      owner = owner_of(office)
      owner.command("/v1/company", {name: " Marsh  & Sons "}, "PUT").first.should eq(200)
      owner.get("/v1/session")[1]["company"].should eq("Marsh & Sons")
      [" ", "pay.evil.example", "x" * 81].each { |name| owner.command("/v1/company", {name: name}, "PUT").first.should eq(422) }
      tom = Visitor.new.tap(&.sign_in(office.add("Tom", AccessLevel::BOOKKEEPER)[1]))
      tom.command("/v1/company", {name: "Mine"}, "PUT").first.should eq(403)
      owner.get("/v1/session")[1]["company"].should eq("Marsh & Sons")
    end

    it "lets everybody choose their own name, but not one that is or was somebody else's" do
      office = Office.new
      owner = owner_of(office)
      gone, _ = office.add("Zoe", AccessLevel::BOOKKEEPER)
      owner.command("/v1/people/#{gone}", method: "DELETE").first.should eq(200)
      viewer = Visitor.new.tap(&.sign_in(office.add("Tom", AccessLevel::VIEWER)[1]))
      viewer.send("/v1/me", {name: "Tom Lind"}, "PUT").first.should eq(204)
      viewer.get("/v1/session")[1]["person"]["name"].should eq("Tom Lind")
      viewer.send("/v1/me", {name: "tom lind"}, "PUT").first.should eq(204)
      ["ADA  MARSH", "Ada Marsh.", "Ａda Marsh", "ZOE", "Bank agent", " ", "www.evil.example", "Tom\0"].each do |name|
        viewer.send("/v1/me", {name: name}, "PUT").first.should eq(name == "Tom\0" ? 204 : 422)
      end
      Visitor.new.send("/v1/me", {name: "Tom"}, "PUT").first.should eq(401)
    end

    it "changes a customer's terms and email, and never their name" do
      office = Office.new
      owner = owner_of(office)
      owner.command("/v1/customers", {id: "c-1", name: "Harbor Inn", termsDays: 14, email: "a@harbor.example"}).first.should eq(200)
      status, changed = owner.command("/v1/customers/c-1", {name: "Other", termsDays: 45, email: " Pay@Harbor.example "}, "PUT")
      {status, changed["customer"]}.should eq({200, JSON.parse(%({"id": "c-1", "name": "Harbor Inn", "termsDays": 45, "email": "pay@harbor.example"}))})
      [{termsDays: 366, email: ""}, {termsDays: -1, email: ""}, {termsDays: 14, email: "nobody"}].each do |wrong|
        owner.command("/v1/customers/c-1", wrong, "PUT").first.should eq(422)
      end
      owner_of(Office.new).command("/v1/customers/c-1", {termsDays: 1}, "PUT").first.should eq(404)
      viewer = Visitor.new.tap(&.sign_in(office.add("Tom", AccessLevel::VIEWER)[1]))
      viewer.command("/v1/customers/c-1", {termsDays: 1}, "PUT").first.should eq(403)
      owner.command("/v1/customers/c-1", {termsDays: 45, email: ""}, "PUT")[1]["customer"]["email"]?.try(&.as_s?).should be_nil
    end

    it "lets an owner invite somebody, who then shows as joined" do
      office = Office.new
      owner = owner_of(office)
      email = "Tom-#{Random::Secure.hex(6)}@office.example"
      status, invited = owner.command("/v1/people", {name: "Tom Lind", email: email, access: "BOOKKEEPER"})
      {status, invited["joined"].as_bool, invited["person"]["email"]}.should eq({200, false, email.downcase})
      mails(office).should eq(1)
      id = invited["person"]["id"].as_s
      owner.command("/v1/people/#{id}/invitation").first.should eq(200)
      mails(office).should eq(2)
      # A worker that sends one of them meanwhile would make a newer link.
      Specs.sql("UPDATE job_outbox SET done_at = now() WHERE org_id = $1", office.org_id)

      Visitor.new.send("/v1/links/use", {token: Links.issue(office.org_id, id)[1], password: PASSWORD}).first.should eq(200)
      _, team = owner.get("/v1/people")
      team.as_a.map { |member| {member["person"]["name"].as_s, member["joined"].as_bool} }.should eq([{"Ada Marsh", true}, {"Tom Lind", true}])
      owner.command("/v1/people/#{id}/invitation").first.should eq(422)
    end

    it "refuses an address that is taken here or anywhere, or is none" do
      office = Office.new
      owner = owner_of(office)
      [office.email, office.email.upcase, "nobody", "two@a.example, three@b.example", "a@b.example\r\nBcc: c@d.example"].each do |email|
        owner.command("/v1/people", {name: "Tom", email: email, access: "VIEWER"}).first.should eq(422)
      end
      owner.command("/v1/people", {name: "Tom", email: "t@office.example", access: "ADMIN"}).first.should eq(422)
      mails(office).should eq(0)
    end

    it "never says that an address belongs to another company, except to whoever reads its mail" do
      office, other = Office.new, Office.new
      owner = owner_of(office)
      status, invited = owner.command("/v1/people", {name: "Ada", email: other.email, access: "OWNER"})
      {status, invited["joined"].as_bool}.should eq({200, false})
      link = Links.issue(office.org_id, invited["person"]["id"].as_s)[1]
      status, answer = Visitor.new.send("/v1/links/use", {token: link, password: "another long password"})
      {status, answer["error"]["code"]}.should eq({422, "email_taken"})
      # The first company keeps its owner, under the password they chose.
      Visitor.new.sign_in(other.email, "another long password").should eq({401, "not_right"})
      there = Visitor.new.tap(&.sign_in(other.email))
      there.get("/v1/session")[1]["person"]["id"].should eq(other.person_id)
      owner.get("/v1/people")[1].as_a.map(&.["joined"].as_bool).should eq([true, false])
      # Once they have left there, the address is free, and the link was not spent.
      other.add("Eve", AccessLevel::OWNER)
      there.command("/v1/people/#{other.person_id}", method: "DELETE").first.should eq(200)
      Visitor.new.send("/v1/links/use", {token: link, password: "another long password"}).first.should eq(200)
      Visitor.new.sign_in(other.email, "another long password").first.should eq(204)
    end

    it "changes what somebody may do from their next request on" do
      office = Office.new
      id, email = office.add("Tom", AccessLevel::BOOKKEEPER)
      tom = Visitor.new.tap(&.sign_in(email))
      customer = {id: "c-1", name: "Harbor Inn", termsDays: 14}
      tom.command("/v1/customers", customer).first.should eq(200)
      tom.command("/v1/people/#{office.person_id}", method: "DELETE").first.should eq(403)
      tom.command("/v1/policy", {autoPost: true}, method: "PUT").first.should eq(403)
      owner_of(office).command("/v1/people/#{id}", {access: "VIEWER"}, method: "PUT").first.should eq(200)
      tom.command("/v1/customers", {id: "c-2", name: "Mill Bakery", termsDays: 14}).first.should eq(403)
      tom.get("/v1/books").first.should eq(200)
    end

    it "refuses what was already waiting for its turn when somebody lost their access" do
      office = Office.new
      id, email = office.add("Tom", AccessLevel::BOOKKEEPER)
      tom = Visitor.new.tap(&.sign_in(email))
      held, answered = Channel(Nil).new, Channel(Int32).new
      spawn do
        Books.change(office.org_id) do |books|
          People::UpdateService.new(books, office.person_id, books.now).call(id, AccessLevel::VIEWER)
          held.send(nil)
          sleep 300.milliseconds
        end
      end
      held.receive
      spawn { answered.send(tom.command("/v1/customers", {id: "c-1", name: "Harbor Inn", termsDays: 14}).first) }
      answered.receive.should eq(403)
      Books.view(office.org_id, &.customer("c-1")).should be_nil
    end

    it "ends somebody's access at once, keeps their name, and frees their address" do
      office = Office.new
      id, email = office.add("Tom", AccessLevel::BOOKKEEPER)
      tom, owner = Visitor.new.tap(&.sign_in(email)), owner_of(office)
      owner.command("/v1/people/#{id}", method: "DELETE").first.should eq(200)
      tom.get("/v1/session").first.should eq(401)
      person = owner.get("/v1/books")[1]["people"].as_a.find! { |each| each["id"] == id }
      {person["name"], person["leftAt"]?.nil?}.should eq({"Tom", false})
      owner.get("/v1/people")[1].as_a.size.should eq(1)
      owner.command("/v1/people/#{id}", {access: "OWNER"}, method: "PUT").first.should eq(404)
      owner.command("/v1/people", {name: "Tom", email: email, access: "VIEWER"}).first.should eq(200)
    end

    it "takes back the waiting approvals of whoever may no longer approve" do
      office = Office.new
      owner = owner_of(office)
      ["DELETE", "PUT"].each do |method|
        id, _ = office.add("Tom", AccessLevel::BOOKKEEPER)
        proposal = Books.change(office.org_id) { |books| books.pending_proposals.first? || propose(books) }
        Books.change(office.org_id) { |books| Proposals::ApproveService.new(books, id, books.now).call(proposal.id, proposal.revision, nil, true) }.kind.should eq("awaiting_second")
        owner.command("/v1/people/#{id}", {access: "VIEWER"}, method: method).first.should eq(200)
        waiting = Books.view(office.org_id, &.proposal(proposal.id)) || raise "It is gone"
        {waiting.approvals.size, waiting.bank_verified_by, waiting.revision}.should eq({0, nil, proposal.revision + 2})
      end
    end

    it "sends only so many invitations, to a name that is one short line" do
      office = Office.new
      owner = owner_of(office)
      invite = ->(name : String, n : Int32) { owner.command("/v1/people", {name: name, email: "i#{n}-#{office.email}", access: "VIEWER"}) }
      ["Win at https://evil.example", "www.evil.example", "Visit evil.example now"].each { |name| invite.call(name, 0).first.should eq(422) }
      invite.call("x" * 81, 0).first.should eq(422)
      invite.call("Tom\n\nLind", 0)[1]["person"]["name"].should eq("Tom Lind")
      # Those that were refused count as well, or trying addresses would be free.
      (1...People::CreateService::INVITATIONS - 4).each { |number| invite.call("Tom", number).first.should eq(200) }
      status, body = invite.call("Tom", 99)
      {status, body["error"]["code"]}.should eq({422, "too_many_attempts"})
    end

    it "always leaves an owner who can get in" do
      office = Office.new
      owner = owner_of(office)
      owner.command("/v1/people/#{office.person_id}", {access: "VIEWER"}, method: "PUT").first.should eq(422)
      # Somebody who was only invited may never come.
      owner.command("/v1/people", {name: "Eve", email: "eve-#{office.email}", access: "OWNER"}).first.should eq(200)
      owner.command("/v1/people/#{office.person_id}", method: "DELETE").first.should eq(422)
      office.add("Tom", AccessLevel::OWNER)
      owner.command("/v1/people/#{office.person_id}", method: "DELETE").first.should eq(200)
      owner.get("/v1/session").first.should eq(401)
    end

    it "reaches nobody in another company, and nobody in a sample" do
      office, other = Office.new, Office.new
      owner = owner_of(office)
      owner.command("/v1/people/#{other.person_id}", method: "DELETE").first.should eq(404)
      owner.command("/v1/people/agent-bank", method: "DELETE").first.should eq(404)
      sample = Company.new
      sample.send("/v1/people", {name: "Tom", email: "t@office.example", access: "VIEWER"}).status_code.should eq(422)
      sample.send("/v1/people/tom", {} of String => String, method: "DELETE").status_code.should eq(422)
    end
  end

  describe "One's own account" do
    it "changes a password, which ends every other session" do
      office = Office.new
      here, elsewhere = owner_of(office), owner_of(office)
      here.send("/v1/password", {password: "not the password", newPassword: "another long password"}).first.should eq(401)
      here.send("/v1/password", {password: PASSWORD, newPassword: "short"}).first.should eq(422)
      here.send("/v1/password", {password: PASSWORD, newPassword: "another long password"}).first.should eq(204)
      here.get("/v1/session").first.should eq(200)
      elsewhere.get("/v1/session").first.should eq(401)
      Visitor.new.sign_in(office.email).first.should eq(401)
    end

    it "turns codes on and off" do
      office = Office.new
      owner = owner_of(office)
      _, made = owner.send("/v1/two-step/secret")
      secret = made["secret"].as_s
      made["address"].as_s.should start_with("otpauth://totp/Northstar%3Aowner-")
      code = OneTimeCodes.code_for(OneTimeCodes.decode(secret), OneTimeCodes.step_at(Time.utc))
      status, answer = owner.send("/v1/two-step", {password: PASSWORD, secret: secret, code: code})
      {status, answer["codes"].as_a.size, answer["codes"][0].as_s.matches?(/\A([a-z2-7]{4}-){3}[a-z2-7]{4}\z/)}.should eq({200, 10, true})
      Visitor.new.sign_in(office.email).should eq({401, "code_required"})
      owner.send("/v1/two-step/off", {password: "not the password"}).first.should eq(401)
      status, refused = owner.send("/v1/two-step/off", {password: PASSWORD})
      {status, refused["error"]["code"].as_s}.should eq({401, "code_required"})
      owner.send("/v1/two-step/off", {password: PASSWORD, code: answer["codes"][0].as_s}).first.should eq(204)
      Visitor.new.sign_in(office.email).first.should eq(204)
    end
  end
end
