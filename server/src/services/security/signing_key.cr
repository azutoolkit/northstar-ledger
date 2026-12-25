require "openssl"

module Northstar
  # A key pair to sign with (ECDSA on P-256), and the certificate that shows its public half. Crystal's own OpenSSL has neither.
  class SigningKey
    # Curve P-256, as OpenSSL numbers it.
    CURVE = 415
    HALF  =  32

    @[Link("crypto")]
    lib LibSigning
      alias Pointer = Void*
      fun ec_generate = EC_KEY_generate_key(key : LibCrypto::EC_KEY) : Int32
      fun pkey_new = EVP_PKEY_new : Pointer
      fun pkey_set_ec = EVP_PKEY_set1_EC_KEY(pkey : Pointer, key : LibCrypto::EC_KEY) : Int32
      fun pkey_free = EVP_PKEY_free(pkey : Pointer)
      fun sign_init = EVP_DigestSignInit(ctx : LibCrypto::EVP_MD_CTX, pctx : Pointer*, type : LibCrypto::EVP_MD, engine : Pointer, pkey : Pointer) : Int32
      fun sign = EVP_DigestSign(ctx : LibCrypto::EVP_MD_CTX, sig : UInt8*, siglen : LibC::SizeT*, tbs : UInt8*, tbslen : LibC::SizeT) : Int32
      alias Bio = LibCrypto::Bio*
      fun mem = BIO_s_mem : LibCrypto::BioMethod*
      fun bio_from = BIO_new_mem_buf(buf : UInt8*, len : Int32) : Bio
      fun bio_read = BIO_read(bio : Bio, buf : UInt8*, len : Int32) : Int32
      fun write_key = PEM_write_bio_PrivateKey(bio : Bio, pkey : Pointer, cipher : Pointer, pass : Pointer, size : Int32, callback : Pointer, arg : Pointer) : Int32
      fun read_key = PEM_read_bio_PrivateKey(bio : Bio, out : Pointer*, callback : Pointer, arg : Pointer) : Pointer
      fun write_certificate = PEM_write_bio_X509(bio : Bio, x509 : LibCrypto::X509) : Int32
      fun x509_version = X509_set_version(x509 : LibCrypto::X509, version : LibC::Long) : Int32
      fun x509_serial = X509_get_serialNumber(x509 : LibCrypto::X509) : Pointer
      fun integer_set = ASN1_INTEGER_set(integer : Pointer, value : LibC::Long) : Int32
      fun x509_not_before = X509_getm_notBefore(x509 : LibCrypto::X509) : Pointer
      fun x509_not_after = X509_getm_notAfter(x509 : LibCrypto::X509) : Pointer
      fun time_set = ASN1_TIME_set(time : Pointer, at : LibC::TimeT) : Pointer
      fun x509_pubkey = X509_set_pubkey(x509 : LibCrypto::X509, pkey : Pointer) : Int32
      fun x509_issuer = X509_set_issuer_name(x509 : LibCrypto::X509, name : LibCrypto::X509_NAME) : Int32
      fun x509_sign = X509_sign(x509 : LibCrypto::X509, pkey : Pointer, md : LibCrypto::EVP_MD) : Int32
    end

    TEXT = 0x1001 # MBSTRING_ASC

    def self.generate : self
      ec = there(LibCrypto.ec_key_new_by_curve_name(CURVE))
      begin
        done LibSigning.ec_generate(ec)
        key = there(LibSigning.pkey_new)
        done LibSigning.pkey_set_ec(key, ec)
        new(key)
      ensure
        LibCrypto.ec_key_free(ec)
      end
    end

    def self.read(pem : String) : self
      bio = there(LibSigning.bio_from(pem.to_unsafe, pem.bytesize))
      new(there(LibSigning.read_key(bio, nil, nil, nil)))
    ensure
      bio.try { |open| LibCrypto.BIO_free(open) }
    end

    private def initialize(@key : Void*)
    end

    def finalize
      LibSigning.pkey_free(@key)
    end

    # The private half. Whoever keeps this seals it.
    def pem : String
      written { |bio| LibSigning.write_key(bio, @key, nil, nil, 0, nil, nil) }
    end

    # Signed by itself: whoever gets it trusts it because somebody handed it over.
    def certificate(name : String, from : Time, to : Time) : String
      x509 = there(LibCrypto.x509_new)
      done LibSigning.x509_version(x509, 2)
      done LibSigning.integer_set(LibSigning.x509_serial(x509), Random::Secure.rand(Int32::MAX).to_i64 + 1)
      there(LibSigning.time_set(LibSigning.x509_not_before(x509), from.to_unix))
      there(LibSigning.time_set(LibSigning.x509_not_after(x509), to.to_unix))
      done LibSigning.x509_pubkey(x509, @key)
      subject = LibCrypto.x509_get_subject_name(x509)
      there(LibCrypto.x509_name_add_entry_by_txt(subject, "CN", TEXT, name, name.bytesize, -1, 0))
      done LibSigning.x509_issuer(x509, subject)
      done LibSigning.x509_sign(x509, @key, LibCrypto.evp_sha256)
      written { |bio| LibSigning.write_certificate(bio, x509) }
    ensure
      x509.try { |open| LibCrypto.x509_free(open) }
    end

    # The two numbers of the signature after one another, the way a web token has them.
    def sign(text : String) : Bytes
      context = there(LibCrypto.evp_md_ctx_new)
      done LibSigning.sign_init(context, nil, LibCrypto.evp_sha256, nil, @key)
      signature, size = Bytes.new(256), LibC::SizeT.new(256)
      done LibSigning.sign(context, signature, pointerof(size), text.to_unsafe, text.bytesize)
      SigningKey.halves(signature[0, size])
    ensure
      context.try { |open| LibCrypto.evp_md_ctx_free(open) }
    end

    # OpenSSL answers a sequence of two integers, each as long as it needs to be.
    protected def self.halves(der : Bytes) : Bytes
      first = der[4, der[3]]
      second = der[4 + first.size + 2, der[4 + first.size + 1]]
      joined = Bytes.new(2 * HALF)
      {first, second}.each_with_index do |number, index|
        number = number[number.size - HALF, HALF] if number.size > HALF
        number.copy_to(joined + ((index + 1) * HALF - number.size))
      end
      joined
    end

    protected def self.there(pointer : T) : T forall T
      pointer.null? ? raise OpenSSL::Error.new("signing") : pointer
    end

    protected def self.done(result : Int32) : Nil
      raise OpenSSL::Error.new("signing") if result <= 0
    end

    private def there(pointer : T) : T forall T
      SigningKey.there(pointer)
    end

    private def done(result : Int32) : Nil
      SigningKey.done(result)
    end

    private def written(& : LibCrypto::Bio* -> Int32) : String
      bio = there(LibCrypto.BIO_new(LibSigning.mem))
      done(yield bio)
      text, part = IO::Memory.new, Bytes.new(1024)
      while (read = LibSigning.bio_read(bio, part, part.size)) > 0
        text.write(part[0, read])
      end
      text.to_s
    ensure
      bio.try { |open| LibCrypto.BIO_free(open) }
    end
  end
end
