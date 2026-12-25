require "./keeping"

module Northstar
  # Makes the key Northstar signs with at NetSuite, and the certificate somebody uploads there. Whoever asks again before it
  # is used gets the same one, so what was uploaded still fits.
  class Connections::CreateCertificateService
    include Connections::Keeping

    # NetSuite takes none that lasts longer than two years.
    LASTING = 728.days
    # One that lies around for longer is not worth starting with.
    FRESH = 30.days

    def self.purpose(org_id : Int64) : String
      "certificate #{org_id}"
    end

    def call : Connections::CertificateResponse
      change do |books|
        check_alone(books, "netsuite")
        found = books.certificate
        found = make(books) if found.nil? || found.ends_at < books.now + LASTING - FRESH || !readable?(books, found)
        Connections::CertificateResponse.new(certificate: found.certificate, ends_on: Dates.of(found.ends_at))
      end
    end

    # The server's own secret may have changed since.
    private def readable?(books : Books, certificate : Certificate) : Bool
      !Sealed.open(certificate.sealed_key, CreateCertificateService.purpose(books.org_id)).empty?
    rescue Sealed::Broken
      false
    end

    private def make(books : Books) : Certificate
      key, ends_at = SigningKey.generate, books.now + LASTING
      Certificate.new(
        sealed_key: Sealed.seal(key.pem, CreateCertificateService.purpose(books.org_id)), ends_at: ends_at,
        # Clocks differ a little.
        certificate: key.certificate("Northstar Ledger", books.now - 1.hour, ends_at),
      ).tap { |certificate| books.save_certificate(certificate) }
    end
  end
end
