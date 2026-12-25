module Northstar
  # The certificate that is on its way to NetSuite.
  class Books
    def certificate : Certificate?
      rows(:certificates).first(as: Certificate)
    end

    def save_certificate(certificate : Certificate) : Nil
      drop_certificate
      DATABASE.insert.into(:certificates).values(
        org_id: org_id, sealed_key: certificate.sealed_key, certificate: certificate.certificate, ends_at: certificate.ends_at,
      ).commit
    end

    def drop_certificate : Nil
      DATABASE.with_connection(&.exec("DELETE FROM certificates WHERE org_id = $1", org_id))
    end
  end
end
