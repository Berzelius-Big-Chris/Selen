require "yaml"
require "file_utils"
require "../version"

module Selen
  module Server
    class ConfigError < Exception; end

    class Config
      include YAML::Serializable

      property port : Int32 = 4433
      property bind : String = "0.0.0.0"
      property max_connections : Int32 = 50
      property message_buffer_size : Int32 = 50
      property admin_fingerprint : String = ""
      property server_name : String = "Selen Server"
      property log_level : String = "info"
      # Abuse protection
      property handshake_timeout : Int32 = 5          # seconds; 0 = no timeout
      property max_messages_per_second : Int32 = 10   # 0 = no rate limit
      # nil or empty = open server; any entries = restrict to listed fingerprints
      property whitelist : Array(String)? = nil

      def initialize
      end

      def self.load(path : String) : Config
        content = File.read(path)
        config = Config.from_yaml(content)
        config.validate!
        config
      rescue File::NotFoundError
        raise ConfigError.new("Config file not found: #{path}")
      rescue e : YAML::ParseException
        raise ConfigError.new("Invalid YAML in config file: #{e.message}")
      end

      def self.load_or_default(path : String = Selen.server_config_path.to_s) : Config
        unless File.exists?(path)
          write_default(path)
        end
        load(path)
      end

      def self.write_default(path : String = Selen.server_config_path.to_s) : Nil
        FileUtils.mkdir_p(File.dirname(path))
        File.write(path, DEFAULT_YAML)
        STDERR.puts "Created default config at #{path}"
      end

      # Returns true when the given fingerprint is permitted to connect.
      # An empty or absent whitelist means open server (anyone can connect).
      # Comparison is case-insensitive and ignores spaces.
      def whitelisted?(fingerprint : String) : Bool
        wl = @whitelist
        return true if wl.nil? || wl.empty?
        normalized = fingerprint.gsub(" ", "").downcase
        wl.any? { |allowed| allowed.gsub(" ", "").downcase == normalized }
      end

      def validate! : Nil
        unless (1..65535).includes?(port)
          raise ConfigError.new("Invalid port #{port}: must be between 1 and 65535")
        end
        unless max_connections > 0
          raise ConfigError.new("max_connections must be positive")
        end
        unless message_buffer_size > 0
          raise ConfigError.new("message_buffer_size must be positive")
        end
        valid_levels = ["debug", "info", "warn", "error"]
        unless valid_levels.includes?(log_level.downcase)
          raise ConfigError.new("Invalid log_level '#{log_level}': must be one of #{valid_levels.join(", ")}")
        end
      end

      DEFAULT_YAML = <<-YAML
        # Selen Server Configuration

        # TCP port to listen on.
        port: 4433

        # Bind address. Use "127.0.0.1" to restrict to localhost only.
        bind: "0.0.0.0"

        # Maximum simultaneous connections.
        max_connections: 50

        # Number of recent messages to replay to clients on join.
        message_buffer_size: 50

        # PGP fingerprint of the admin user. Only this user may issue /clear.
        # Leave empty to disable admin commands.
        admin_fingerprint: ""

        # Server name shown to clients on connect.
        server_name: "Selen Server"

        # Log verbosity. One of: debug, info, warn, error.
        log_level: "info"

        # Abuse protection (uncomment to override defaults)
        # handshake_timeout: 5          # seconds to complete handshake (0 = no timeout)
        # max_messages_per_second: 10   # max messages per client per second (0 = no limit)

        # Fingerprint whitelist — only these PGP fingerprints can connect.
        # Leave empty or remove to allow anyone (open server).
        # Matching is case-insensitive and space-insensitive.
        whitelist: []
        YAML
    end
  end
end
