require "../version"

module Selen
  module Crypto
    class PGPError < Exception; end

    # All PGP operations shell out to `gpg` using the Selen-specific GNUPG homedir.
    # Never uses the system ~/.gnupg.
    #
    # IMPORTANT: We never use Process::Redirect::Pipe for output/error in the
    # non-block form of Process.run. When GPG forks gpg-agent, the agent inherits
    # any open pipe write-ends and keeps them open, which prevents Crystal's
    # pipe-drain fibers from seeing EOF, causing the process to hang.
    #
    # All GPG invocations write stderr to a temporary file and read it after the
    # process exits. This avoids any pipe drain fibers entirely.
    module PGP
      # Returns the path to the Selen GNUPG homedir.
      def self.homedir : String
        Selen.gnupg_dir.to_s
      end

      # Check that gpg is available in PATH.
      def self.check_gpg_available! : Nil
        result = Process.run(
          "gpg", ["--version"],
          output: Process::Redirect::Close,
          error: Process::Redirect::Close
        )
        unless result.success?
          raise PGPError.new(
            "gpg is not installed or not in PATH.\n" \
            "Install GnuPG:\n" \
            "  Debian/Ubuntu: apt install gnupg\n" \
            "  Arch:          pacman -S gnupg\n" \
            "  macOS:         brew install gnupg"
          )
        end
      rescue e : File::NotFoundError
        raise PGPError.new("gpg binary not found. Please install GnuPG.")
      end

      # Ensure the GNUPG homedir exists with correct permissions.
      # Also writes a gpg-agent.conf that permits loopback pinentry so
      # batch key generation never needs an interactive pinentry program.
      def self.ensure_homedir : Nil
        dir = Path.new(homedir)
        Dir.mkdir_p(dir.to_s)
        File.chmod(dir.to_s, 0o700)
        agent_conf = dir / "gpg-agent.conf"
        unless File.exists?(agent_conf.to_s)
          File.write(agent_conf.to_s, "allow-loopback-pinentry\n")
        end
      end

      # Generate a new Ed25519/Curve25519 keypair.
      # Returns the fingerprint of the new key.
      def self.generate_keypair(name : String, email : String) : String
        ensure_homedir

        params = <<-GPG
          Key-Type: eddsa
          Key-Curve: Ed25519
          Key-Usage: sign
          Subkey-Type: ecdh
          Subkey-Curve: Curve25519
          Subkey-Usage: encrypt
          Name-Real: #{name}
          Name-Email: #{email}
          Expire-Date: 0
          %no-protection
          %commit
          GPG

        args = base_args + ["--pinentry-mode", "loopback", "--gen-key"]

        # Retry up to 3 times on failure: GPG can transiently segfault due to
        # agent race conditions, especially under load.
        success = false
        status_str = ""
        3.times do |attempt|
          success, status_str = run_gpg(args, input: params)
          break if success
          kill_agent
          sleep(0.3.seconds * (attempt + 1))
        end

        unless success
          raise PGPError.new("Key generation failed: #{status_str}")
        end

        # Extract fingerprint from status output
        # [GNUPG:] KEY_CREATED P <fingerprint>
        if m = status_str.match(/KEY_CREATED [BP] ([0-9A-F]{40})/i)
          return m[1].upcase
        end

        # Fall back to listing keys
        get_own_fingerprint || raise PGPError.new("Failed to retrieve fingerprint after key generation")
      end

      # Export the armored public key for the given fingerprint.
      def self.export_public_key(fingerprint : String) : String
        args = base_args + ["--armor", "--export", fingerprint]
        _success, armored, err = run_gpg_with_stdout(args)

        if armored.empty?
          raise PGPError.new("Export failed for #{fingerprint}: #{err}")
        end

        armored
      end

      # Import an armored public key. Returns the fingerprint.
      def self.import_public_key(armored_key : String) : String
        ensure_homedir

        args = base_args + ["--import"]
        success, status_str = run_gpg(args, input: armored_key)

        unless success
          raise PGPError.new("Import failed: #{status_str}")
        end

        # [GNUPG:] IMPORT_OK <flags> <fingerprint>
        if m = status_str.match(/IMPORT_OK \d+ ([0-9A-F]{40})/i)
          fp = m[1].upcase
          set_key_trust(fp, "6")
          return fp
        end

        # Key already present
        if m = status_str.match(/KEY_CONSIDERED ([0-9A-F]{40})/i)
          fp = m[1].upcase
          set_key_trust(fp, "6")
          return fp
        end

        raise PGPError.new("Could not determine fingerprint after import.\nGPG output: #{status_str}")
      end

      # Encrypt plaintext to one or more recipients and sign with signer_fingerprint.
      # Returns armored PGP message.
      def self.encrypt_and_sign(plaintext : String, recipient_fingerprints : Array(String),
                                signer_fingerprint : String) : String
        args = base_args + ["--armor", "--encrypt", "--sign", "--local-user", signer_fingerprint]
        recipient_fingerprints.each { |fp| args += ["--recipient", fp] }

        success, armored, err = run_gpg_with_stdout(args, input: plaintext)

        unless success && armored.includes?("BEGIN PGP MESSAGE")
          raise PGPError.new("Encryption failed: #{err}")
        end

        armored
      end

      # Decrypt and verify an armored PGP message.
      # Returns {plaintext, signer_fingerprint}.
      # Raises PGPError if decryption fails.
      def self.decrypt_and_verify(armored_message : String) : {String, String}
        args = base_args + ["--decrypt"]
        success, plaintext, err = run_gpg_with_stdout(args, input: armored_message)

        unless success
          raise PGPError.new("Decryption failed: #{err}")
        end

        # Extract signer fingerprint from VALIDSIG status
        # [GNUPG:] VALIDSIG <fingerprint> <date> ...
        signer = ""
        if m = err.match(/VALIDSIG ([0-9A-F]{40})/i)
          signer = m[1].upcase
        end

        {plaintext, signer}
      end

      # Returns the fingerprint of Selen's own key, or nil if no key exists.
      def self.get_own_fingerprint : String?
        args = base_args + ["--list-secret-keys", "--with-colons"]
        _success, output, _err = run_gpg_with_stdout(args)

        output.each_line do |line|
          parts = line.split(":")
          if parts[0] == "fpr" && !parts[9].to_s.empty?
            return parts[9].upcase
          end
        end

        nil
      end

      # Delete a key by fingerprint (both public and secret).
      def self.delete_key(fingerprint : String) : Nil
        secret_args = base_args + ["--delete-secret-and-public-key", fingerprint]
        run_gpg(secret_args, input: "y\ny\n")
      end

      # Kill the gpg-agent associated with this homedir. Used in tests.
      def self.kill_agent : Nil
        Process.run(
          "gpgconf",
          ["--homedir", homedir, "--kill", "gpg-agent"],
          output: Process::Redirect::Close,
          error: Process::Redirect::Close
        )
      rescue
        # gpgconf not available or agent not running — ignore
      end

      # Set the trust level for a key (6 = full trust).
      private def self.set_key_trust(fingerprint : String, level : String) : Nil
        trust_input = "#{fingerprint}:#{level}:\n"
        args = base_args + ["--import-ownertrust"]
        run_gpg(args, input: trust_input)
      end

      private def self.base_args : Array(String)
        ["--homedir", homedir, "--batch", "--yes", "--no-tty", "--status-fd", "2"]
      end

      # Run gpg, discarding stdout. Returns {success, stderr_content}.
      #
      # Uses temp files instead of pipes to avoid Crystal's pipe-drain fibers
      # blocking indefinitely when gpg-agent inherits the pipe write-end.
      private def self.run_gpg(args : Array(String), input : String? = nil) : {Bool, String}
        err_tmp = File.tempfile("selen-gpg-err-")
        begin
          stdin_io = input ? IO::Memory.new(input) : Process::Redirect::Close
          result = Process.run(
            "gpg", args,
            input: stdin_io,
            output: Process::Redirect::Close,
            error: err_tmp
          )
          err_tmp.rewind
          {result.success?, err_tmp.gets_to_end}
        ensure
          err_tmp.close
          err_tmp.delete rescue nil
        end
      end

      # Run gpg capturing stdout and stderr. Returns {success, stdout, stderr}.
      private def self.run_gpg_with_stdout(args : Array(String),
                                            input : String? = nil) : {Bool, String, String}
        out_tmp = File.tempfile("selen-gpg-out-")
        err_tmp = File.tempfile("selen-gpg-err-")
        begin
          stdin_io = input ? IO::Memory.new(input) : Process::Redirect::Close
          result = Process.run(
            "gpg", args,
            input: stdin_io,
            output: out_tmp,
            error: err_tmp
          )
          out_tmp.rewind
          err_tmp.rewind
          {result.success?, out_tmp.gets_to_end, err_tmp.gets_to_end}
        ensure
          out_tmp.close
          err_tmp.close
          out_tmp.delete rescue nil
          err_tmp.delete rescue nil
        end
      end
    end
  end
end
