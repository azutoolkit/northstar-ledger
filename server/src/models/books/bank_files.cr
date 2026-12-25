module Northstar
  value BankFileSettingsRow, sealed : String, saved_by : String, saved_at : Time

  # What the company's bank gets.
  class Books
    def bank_file_settings : BankFileSettings?
      row = bank_file_settings_row
      row && settings_in(row)
    end

    def bank_file_shown : BankFileShown?
      return unless row = bank_file_settings_row
      settings = settings_in(row)
      BankFileShown.new(
        bank_name: settings.bank_name, routing: settings.routing, origin_id: settings.origin_id, company_id: settings.company_id,
        company_name: settings.company_name, balanced_last4: settings.balanced_by.try(&.last4), saved_by: row.saved_by, saved_at: row.saved_at,
      )
    end

    def save_bank_file_settings(settings : BankFileSettings, by : String) : Nil
      sealed = Sealed.seal(settings.to_json, settings_purpose)
      if bank_file_settings_row
        DATABASE.update.table(:bank_file_settings).set(sealed: sealed, saved_by: by, saved_at: now).where(org_id: org_id).commit
      else
        DATABASE.insert.into(:bank_file_settings).values(org_id: org_id, sealed: sealed, saved_by: by, saved_at: now).commit
      end
    end

    # The file of a payment that may still be brought to the bank. It is gone once it was sent or called off.
    def payment_file(run : PaymentRun) : String?
      sealed = rows(:payment_runs).select(:sealed_file).where(id: run.id).first(as: {sealed_file: String?}).try(&.[:sealed_file])
      sealed && Sealed.open(sealed, file_purpose(run.id))
    end

    def keep_payment_file(run : PaymentRun, text : String) : Nil
      update(:payment_runs, run.id).set(sealed_file: Sealed.seal(text, file_purpose(run.id))).commit
    end

    private def bank_file_settings_row : BankFileSettingsRow?
      rows(:bank_file_settings).select(:sealed, :saved_by, :saved_at).first(as: BankFileSettingsRow)
    end

    private def settings_in(row : BankFileSettingsRow) : BankFileSettings
      BankFileSettings.from_json(Sealed.open(row.sealed, settings_purpose))
    end

    private def settings_purpose : String
      "bank-file-settings:#{org_id}"
    end

    private def file_purpose(run_id : String) : String
      "payment-file:#{org_id}:#{run_id}"
    end
  end
end
