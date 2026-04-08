require "option_parser"
require "log"
require "./selen/version"
require "./selen/server/config"
require "./selen/server/server"

Log.setup_from_env(default_level: :info)

config_path = Selen.server_config_path.to_s
init_config = false

OptionParser.parse do |parser|
  parser.banner = "Usage: selen-server [options]"

  parser.on("-c PATH", "--config PATH", "Path to server config file") do |path|
    config_path = path
  end

  parser.on("--init-config", "Generate default config file and exit") do
    init_config = true
  end

  parser.on("-h", "--help", "Show help") do
    puts parser
    exit 0
  end

  parser.on("-v", "--version", "Show version") do
    puts "selen-server #{Selen::VERSION}"
    exit 0
  end
end

if init_config
  Selen::Server::Config.write_default(config_path)
  exit 0
end

config = begin
  Selen::Server::Config.load_or_default(config_path)
rescue e : Selen::Server::ConfigError
  STDERR.puts "Configuration error: #{e.message}"
  exit 1
end

server = Selen::Server::SelenServer.new(config)
server.run
