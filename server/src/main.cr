require "./northstar"

# northstar serve | work | migrate | check
module Northstar::Main
  USAGE = <<-TEXT
    Usage: northstar <command>
      serve    Answer requests (HOST, PORT)
      work     Read bills and do what follows from changes (REDIS_URL)
      migrate  Bring the database up to date, as the role in MIGRATION_DATABASE_URL
      check    Compare every organization's journal with its documents
      company:create NAME OWNER EMAIL  Make a company and invite its owner by email
      companies                        List the companies with their numbers, for PLAID_TRANSFER_COMPANY
      link EMAIL                       Print a link to choose a password, when mail does not arrive
    TEXT

  def self.run(arguments : Array(String)) : Int32
    case arguments.first?
    when "serve"   then serve
    when "work"    then work
    when "migrate" then migrate
    when "check"   then check
    when "company:create"
      arguments.size == 4 ? create_company(arguments[1], arguments[2], arguments[3]) : misused
    when "companies" then list_companies
    when "link"
      arguments.size == 2 ? print_link(arguments[1]) : misused
    else
      misused
    end
  rescue ex : Refusal | Safety::Unsafe
    STDERR.puts ex.message
    1
  end

  private def self.misused : Int32
    STDERR.puts USAGE
    2
  end

  private def self.create_company(name : String, owner : String, email : String) : Int32
    org_id, person_id = Companies::CreateService.new.call(name, owner, email)
    Accounts.send_link(org_id, person_id)
    puts "#{name} is ready, as number #{org_id}. `northstar work` sends #{owner} an invitation."
    0
  end

  private def self.list_companies : Int32
    DATABASE.with_connection(&.query_all("SELECT id, name FROM organizations ORDER BY id", as: {Int64, String})).each { |id, name| puts "#{id}  #{name}" }
    0
  end

  private def self.print_link(email : String) : Int32
    Safety.check_links
    person = Accounts.person_at(Accounts.plain(email))
    return 1.tap { STDERR.puts "Nobody has this address." } unless person
    puts "#{Letters.address}/choose-password##{Links.print(person.org_id, person.id)}"
    0
  end

  private def self.serve : Int32
    app = Northstar.app(sample: Azu::Env.bool("NORTHSTAR_SAMPLE", false))
    Safety.check_server(app.config.host)
    app.start(Northstar.handlers(app))
    0
  end

  private def self.work : Int32
    Safety.check_worker
    Northstar.configure_jobs
    worker = Worker.new
    stop = Channel(Nil).new(2)
    {Signal::INT, Signal::TERM}.each &.trap { stop.send(nil) }
    worker.start
    puts "Working. Stop with Ctrl-C."
    stop.receive
    worker.stop
    0
  end

  private def self.migrate : Int32
    Northstar.migrator.up
    return 0 unless Azu::Env.fetch?("MIGRATION_DATABASE_URL")
    role = URI.parse(Azu::Env.fetch("DATABASE_URL")).user.to_s
    Grants.give(role)
    puts "#{role} may read and add, and change only what is not posted."
    0
  end

  private def self.check : Int32
    organizations = Books::CheckService.organizations
    problems = organizations.flat_map { |id| Books::CheckService.problems(id).map { |problem| "Organization #{id}: #{problem}" } }
    problems.each { |problem| STDERR.puts problem }
    puts "#{organizations.size} organizations checked, #{problems.size} problems"
    problems.empty? ? 0 : 1
  end
end

exit Northstar::Main.run(ARGV)
