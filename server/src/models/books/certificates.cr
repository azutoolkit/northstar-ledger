module Northstar
  # The certificate that is on its way to NetSuite.
  class Books
    def certificate : Certificate?
      Records::Certificate.of(org_id).first(as: Certificate)
    end

    def save_certificate(certificate : Certificate) : Nil
      drop_certificate
      Records::Certificate.add(
        org_id, sealed_key: certificate.sealed_key, certificate: certificate.certificate, ends_at: certificate.ends_at)
    end

    def drop_certificate : Nil
      Records::Certificate.remove(org_id).commit
    end
  end
end
