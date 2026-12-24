require "./spec_helper"

# What may outlive a version of this program, or guards a route, and must not follow when a type gets another name.
module Northstar::Specs
  describe "A type with another name" do
    # Redis keeps the names of the steps for bills that are being read. `Azu::Runs.define` gives them.
    it "leaves the steps of a bill that is being read as they are" do
      definition = Azu::Runs.blueprints.find!(&.definition.name.== "bill-intake").definition
      definition.steps.compact_map(&.activity).should eq(%w[Read Propose Post].map { |step| "Northstar::Work::BillIntake::#{step}" })
      definition.hash_id.should eq "87ca6c13ffa9479b"
    end

    # The answers in the fixture were written by an earlier version, one for each command.
    it "still repeats the answer of a command that was done before" do
      company = Company.new
      JSON.parse(File.read("#{__DIR__}/fixtures/answers.json")).as_a.each_with_index do |answer, index|
        command = answer["command"]
        Books.change(company.org_id, &.add_receipt("before-#{index}", Receipt.new(actor_id: "elena", command: command, outcome: answer["outcome"])))
        method, path = command["do"].as_s.split(' ', 2)
        response = company.send(path, command["with"], key: "before-#{index}", method: method)
        {path, response.status_code, JSON.parse(response.body)}.should eq({path, 200, answer["outcome"]})
      end
    end

    # The lock has the roles. This list also has who gets in without a session, and how much each route reads.
    it "guards every route as before" do
      routes = APP.router.registered_routes.reject(&.auto_head?).map do |route|
        role = route.public? ? "public" : route.effective_requirement(APP.config.auth).try(&.roles.join(",")) || "anybody"
        agents = route.effective_requirement(APP.config.auth).try(&.agents)
        "#{route.method.to_s.upcase} #{route.path} #{role} #{agents} #{route.options.max_body_size}".rstrip
      end
      found = routes.sort.join('\n') + "\n"
      fixture = "#{__DIR__}/fixtures/routes.txt"
      File.write(fixture, found) if ENV["UPDATE_LOCK"]?
      found.should eq File.read(fixture)
    end
  end
end
