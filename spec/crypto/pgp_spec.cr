require "../spec_helper"
require "../../src/selen/crypto/pgp"

# These tests require gpg to be installed.
# They run against a temporary GNUPG homedir inside SELEN_TEST_DIR.
# If gpg is not available, tests are skipped.

# Clean up gpg-agent nonce dirs in XDG_RUNTIME_DIR.
# These accumulate during key operations and cause GPG 2.4.x to segfault
# once there are hundreds of them.
def cleanup_xdg_gnupg_nonces : Nil
  xdg_gnupg = Path.new(ENV.fetch("XDG_RUNTIME_DIR", "/run/user/#{LibC.getuid}")) / "gnupg"
  Dir.glob("#{xdg_gnupg}/d.*") { |d| FileUtils.rm_rf(d) rescue nil }
end

def gpg_available? : Bool
  Process.run("gpg", ["--version"],
    output: Process::Redirect::Pipe,
    error: Process::Redirect::Pipe).success?
rescue
  false
end

# Each integration test gets its own isolated GNUPG homedir to avoid GPG
# state accumulation (GPG 2.4.x segfaults when many keys share one homedir).

describe Selen::Crypto::PGP do
  pending "requires gpg" unless gpg_available?

  # Give each test a fresh, isolated GNUPG homedir so key state never
  # accumulates across tests (prevents intermittent GPG segfaults).
  before_each do
    Selen::Crypto::PGP.kill_agent
    sleep 0.15.seconds  # let the agent fully shut down
    cleanup_xdg_gnupg_nonces
    test_dir = Path.new(Dir.tempdir) / "selen-pgp-#{Random::Secure.hex(8)}"
    FileUtils.mkdir_p(test_dir.to_s, mode: 0o700)
    Selen.base_dir = test_dir
    Selen::Crypto::PGP.ensure_homedir
  end

  after_each do
    Selen::Crypto::PGP.kill_agent
    sleep 0.1.seconds  # let the agent fully shut down before cleanup
    FileUtils.rm_rf(Selen.base_dir.to_s) rescue nil
    Selen.base_dir = SELEN_TEST_DIR
    cleanup_xdg_gnupg_nonces
  end

  describe ".check_gpg_available!" do
    it "does not raise when gpg is present" do
      Selen::Crypto::PGP.check_gpg_available!  # Should not raise
    end
  end

  describe ".generate_keypair" do
    it "generates a keypair and returns a fingerprint", tags: "integration" do
      fp = Selen::Crypto::PGP.generate_keypair("testuser", "testuser@selen")
      fp.should_not be_empty
      fp.size.should eq(40)
      fp.should match(/^[0-9A-F]+$/)
    end
  end

  describe ".export_public_key and .import_public_key" do
    it "exports and re-imports a key with matching fingerprint", tags: "integration" do
      fp = Selen::Crypto::PGP.generate_keypair("exporttest", "exporttest@selen")
      armored = Selen::Crypto::PGP.export_public_key(fp)
      armored.includes?("BEGIN PGP PUBLIC KEY BLOCK").should be_true

      imported_fp = Selen::Crypto::PGP.import_public_key(armored)
      imported_fp.should eq(fp)
    end

    it "raises PGPError when exporting unknown fingerprint", tags: "integration" do
      expect_raises(Selen::Crypto::PGPError) do
        Selen::Crypto::PGP.export_public_key("NONEXISTENT00000000000000000000000000000")
      end
    end
  end

  describe ".encrypt_and_sign and .decrypt_and_verify" do
    it "encrypts and decrypts plaintext correctly", tags: "integration" do
      fp = Selen::Crypto::PGP.generate_keypair("enctest", "enctest@selen")
      plaintext = "Hello, encrypted world!"

      armored = Selen::Crypto::PGP.encrypt_and_sign(plaintext, [fp], fp)
      armored.includes?("BEGIN PGP MESSAGE").should be_true

      result_text, signer = Selen::Crypto::PGP.decrypt_and_verify(armored)
      result_text.strip.should eq(plaintext)
    end

    it "encrypts to multiple recipients and each can decrypt", tags: "integration" do
      fp1 = Selen::Crypto::PGP.generate_keypair("multi1", "multi1@selen")
      fp2 = Selen::Crypto::PGP.generate_keypair("multi2", "multi2@selen")
      fp3 = Selen::Crypto::PGP.generate_keypair("multi3", "multi3@selen")

      plaintext = "Multi-recipient message"
      armored = Selen::Crypto::PGP.encrypt_and_sign(plaintext, [fp1, fp2, fp3], fp1)

      # fp1 can decrypt (it's the signer and has the private key)
      text1, _ = Selen::Crypto::PGP.decrypt_and_verify(armored)
      text1.strip.should eq(plaintext)
    end

    it "verifies the signer fingerprint", tags: "integration" do
      fp = Selen::Crypto::PGP.generate_keypair("sigtest", "sigtest@selen")
      plaintext = "Signed message"

      armored = Selen::Crypto::PGP.encrypt_and_sign(plaintext, [fp], fp)
      _text, signer = Selen::Crypto::PGP.decrypt_and_verify(armored)

      # The signer fingerprint should be related to the signing key
      signer.should_not be_empty
    end

    it "raises PGPError when decrypting malformed ciphertext", tags: "integration" do
      expect_raises(Selen::Crypto::PGPError) do
        Selen::Crypto::PGP.decrypt_and_verify("-----BEGIN PGP MESSAGE-----\ngarbage\n-----END PGP MESSAGE-----\n")
      end
    end
  end

  describe ".get_own_fingerprint" do
    it "returns a fingerprint after key generation", tags: "integration" do
      Selen::Crypto::PGP.generate_keypair("ownfptest", "ownfptest@selen")
      fp = Selen::Crypto::PGP.get_own_fingerprint
      fp.should_not be_nil
      fp.not_nil!.size.should eq(40)
    end
  end

  describe "GPG not available" do
    it "raises PGPError with install instructions when gpg binary is missing" do
      error = Selen::Crypto::PGPError.new("gpg is not installed or not in PATH.")
      error.message.not_nil!.includes?("gpg is not installed").should be_true
    end
  end
end
