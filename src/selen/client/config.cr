require "yaml"
require "file_utils"
require "../version"

module Selen
  module Client
    class ConfigError < Exception; end

    struct ServerEntry
      include YAML::Serializable

      property name : String
      property host : String
      property port : Int32

      def initialize(@name, @host, @port)
      end
    end

    class Config
      include YAML::Serializable

      # Available name colors (ANSI 256-color codes)
      COLOR_PALETTE = [1, 2, 3, 4, 5, 6, 7, 214]
      COLOR_NAMES   = ["red", "green", "yellow", "blue", "magenta", "cyan", "white", "orange"]
      DEFAULT_COLOR = 6

      property nickname : String = "user"
      property name_color : Int32 = DEFAULT_COLOR
      property pgp_fingerprint : String = ""
      property servers : Array(ServerEntry) = [] of ServerEntry

      def initialize
      end

      def self.load(path : String) : Config
        content = File.read(path)
        config = Config.from_yaml(content)
        config.normalize!
        config
      rescue File::NotFoundError
        raise ConfigError.new("Config file not found: #{path}")
      rescue e : YAML::ParseException
        raise ConfigError.new("Invalid YAML in client config: #{e.message}")
      end

      def self.load_or_default(path : String = Selen.client_config_path.to_s) : Config
        if File.exists?(path)
          load(path)
        else
          Config.new
        end
      end

      def save(path : String = Selen.client_config_path.to_s) : Nil
        FileUtils.mkdir_p(File.dirname(path))
        File.write(path, to_yaml)
      end

      def add_server(name : String, host : String, port : Int32) : Nil
        servers << ServerEntry.new(name, host, port)
      end

      def color_name : String
        idx = COLOR_PALETTE.index(name_color)
        idx ? COLOR_NAMES[idx] : "color #{name_color}"
      end

      def next_color : Nil
        idx = COLOR_PALETTE.index(name_color) || -1
        self.name_color = COLOR_PALETTE[(idx + 1) % COLOR_PALETTE.size]
      end

      def normalize! : Nil
        self.name_color = DEFAULT_COLOR unless COLOR_PALETTE.includes?(name_color)
        self.nickname = "user" if nickname.strip.empty?
      end
    end
  end
end
