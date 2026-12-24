require "./northstar"

# northstar serve | work | migrate | check
module Northstar::Main
  USAGE = <<-TEXT
    Usage: northstar <command>
      serve    Answer requests (HOST, PORT)
      work     Read bills and do what follows from changes (REDIS_URL)
      migrate  Bring the database up to date
      check    Compare every organization's journal with its documents
    TEXT

  def self.run(command : String?) : Int32
    case command
    when "serve"   then serve
    when "work"    then work
    when "migrate" then migrate
    when "check"   then check
    else
      STDERR.puts USAGE
      2
    end
  end

  private def self.serve : Int32
    app = Northstar.app(sample: Azu::Env.bool("NORTHSTAR_SAMPLE", false))
    app.start(Northstar.handlers(app))
    0
  end

  private def self.work : Int32
    Work::Worker.configure
    worker = Work::Worker.new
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
    0
  end

  private def self.check : Int32
    organizations = LedgerCheck.organizations
    problems = organizations.flat_map { |id| LedgerCheck.problems(id).map { |problem| "Organization #{id}: #{problem}" } }
    problems.each { |problem| STDERR.puts problem }
    puts "#{organizations.size} organizations checked, #{problems.size} problems"
    problems.empty? ? 0 : 1
  end
end

exit Northstar::Main.run(ARGV.first?)
