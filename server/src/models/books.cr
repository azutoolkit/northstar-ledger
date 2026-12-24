module Northstar
  # One organization's rows, read and written inside a transaction. Nothing here decides anything: the rules are in
  # `src/services` and `src/ledger`.
  class Books
    getter organization : OrganizationRow

    # Opens the books for a change. The organization's row is locked first, so its commands run one after another:
    # entry numbers have no gaps, and no command decides on something another one is changing.
    def self.change(org_id : Int64, & : Books -> T) : T forall T
      # The answer may be nil or false, which the transaction's own answer could not be told from a rollback.
      answers = [] of T
      DATABASE.transaction do
        organization = DATABASE.query.from(:organizations).where(id: org_id).lock.first!(as: OrganizationRow)
        answers << yield new(organization)
      end
      raise "The change was rolled back" if answers.empty?
      answers.first
    end

    # Opens the books to look at, without holding anybody up.
    def self.view(org_id : Int64, & : Books -> T) : T forall T
      yield new(DATABASE.query.from(:organizations).where(id: org_id).first!(as: OrganizationRow))
    end

    def initialize(@organization : OrganizationRow)
    end

    def org_id : Int64
      organization.id
    end

    # In whole seconds: the interface shows no less, and PostgreSQL would round what is finer.
    def now : Time
      organization.fixed_now || Azu::Clock.now.to_utc.at_beginning_of_second
    end

    private def any?(sql : String, *args) : Bool
      !DATABASE.with_connection(&.query_one?(sql, org_id, *args, as: Int32)).nil?
    end

    private def ids_from(sql : String, *args) : Array(String)
      DATABASE.with_connection(&.query_all(sql, org_id, *args, as: String))
    end

    private def rows(table : Symbol) : CQL::Query
      DATABASE.query.from(table).where(org_id: org_id)
    end

    private def ordered(table : Symbol) : CQL::Query
      rows(table).order(position: :asc)
    end

    private def update(table : Symbol, id : String) : CQL::Update
      DATABASE.update.table(table).where(org_id: org_id, id: id)
    end

    private def json(value) : JSON::Any?
      JSON.parse(value.to_json) unless value.nil?
    end
  end
end
