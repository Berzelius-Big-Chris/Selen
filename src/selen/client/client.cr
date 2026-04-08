require "./config"
require "./ui/app"
require "../crypto/pgp"
require "../version"

module Selen
  module Client
    class SelenClient
      def initialize
        @config_path = Selen.client_config_path.to_s
      end

      def run : Nil
        Crypto::PGP.check_gpg_available!
        Crypto::PGP.ensure_homedir

        config = Config.load_or_default(@config_path)

        if config.pgp_fingerprint.empty?
          fp = Crypto::PGP.generate_keypair(config.nickname, "#{config.nickname}@selen")
          config.pgp_fingerprint = fp
          FileUtils.mkdir_p(File.dirname(@config_path))
          File.open(@config_path, "w") { |f| config.to_yaml(f) }
        end

        UI::App.new(config).run
      rescue e : Crypto::PGPError
        STDERR.puts "Error: #{e.message}"
        exit 1
      end
    end
  end
end
