require "./create_certificate_service"

module Northstar
  # Connects NetSuite with the certificate somebody uploaded there.
  class Connections::CreateNetSuiteService
    include Connections::Keeping

    def call(address : String, client_id : String, certificate_id : String) : Connections::ShowResponse
      check_now
      certificate = Books.view(@member.org_id, &.certificate) || Northstar.refuse("wrong_state", "Make a certificate first, and upload it in NetSuite.")
      keys = asking("netsuite") { NetSuite::Keys.new(NetSuite.company(address), client_id.strip, certificate_id.strip, opened(certificate)) }
      shown = keep("netsuite", keys, NetSuite.new(keys, nil), renew_at: certificate.ends_at)
      change(&.drop_certificate)
      shown
    end

    private def opened(certificate : Certificate) : String
      Sealed.open(certificate.sealed_key, CreateCertificateService.purpose(@member.org_id))
    rescue Sealed::Broken
      raise Provider::Locked.new("#{SECRET_CHANGED.rpartition(". ")[0]}. Make a new certificate.")
    end
  end
end
