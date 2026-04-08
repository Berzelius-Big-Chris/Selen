require "../spec_helper"
require "../../src/selen/server/config"

private def make_whitelist_config(whitelist : Array(String)?) : Selen::Server::Config
  config = Selen::Server::Config.new
  config.whitelist = whitelist
  config
end

describe Selen::Server::Config do
  describe ".load" do
    it "loads a valid YAML config" do
      with_test_dir do
        path = (SELEN_TEST_DIR / "server.yml").to_s
        File.write(path, <<-YAML)
        port: 5000
        bind: "127.0.0.1"
        max_connections: 10
        message_buffer_size: 25
        admin_fingerprint: "ABCD1234"
        server_name: "Test Server"
        log_level: "debug"
        YAML

        config = Selen::Server::Config.load(path)
        config.port.should eq(5000)
        config.bind.should eq("127.0.0.1")
        config.max_connections.should eq(10)
        config.message_buffer_size.should eq(25)
        config.admin_fingerprint.should eq("ABCD1234")
        config.server_name.should eq("Test Server")
        config.log_level.should eq("debug")
      end
    end

    it "raises ConfigError when file does not exist" do
      expect_raises(Selen::Server::ConfigError, /not found/) do
        Selen::Server::Config.load("/nonexistent/path/server.yml")
      end
    end

    it "raises ConfigError on invalid YAML" do
      with_test_dir do
        path = (SELEN_TEST_DIR / "bad.yml").to_s
        File.write(path, "port: [this: is: invalid: yaml:")
        expect_raises(Selen::Server::ConfigError, /Invalid YAML/) do
          Selen::Server::Config.load(path)
        end
      end
    end
  end

  describe ".load_or_default" do
    it "creates default config when file doesn't exist" do
      with_test_dir do
        config_path = SELEN_TEST_DIR / "server.yml"
        File.exists?(config_path.to_s).should be_false

        config = Selen::Server::Config.load_or_default(config_path.to_s)

        File.exists?(config_path.to_s).should be_true
        config.port.should eq(4433)
        config.bind.should eq("0.0.0.0")
        config.message_buffer_size.should eq(50)
        config.server_name.should eq("Selen Server")
      end
    end

    it "creates parent directory if missing" do
      with_test_dir do
        config_path = SELEN_TEST_DIR / "subdir" / "server.yml"
        Dir.exists?((SELEN_TEST_DIR / "subdir").to_s).should be_false

        Selen::Server::Config.load_or_default(config_path.to_s)

        File.exists?(config_path.to_s).should be_true
      end
    end

    it "does not overwrite existing config" do
      with_test_dir do
        config_path = SELEN_TEST_DIR / "server.yml"
        File.write(config_path.to_s, "port: 9999\nbind: \"0.0.0.0\"\nmax_connections: 50\nmessage_buffer_size: 50\nadmin_fingerprint: \"\"\nserver_name: \"Test\"\nlog_level: \"info\"\n")

        config = Selen::Server::Config.load_or_default(config_path.to_s)

        config.port.should eq(9999)
        File.read(config_path.to_s).should contain("9999")
      end
    end
  end

  describe "defaults" do
    it "uses correct default values" do
      config = Selen::Server::Config.new
      config.port.should eq(4433)
      config.bind.should eq("0.0.0.0")
      config.max_connections.should eq(50)
      config.message_buffer_size.should eq(50)
      config.admin_fingerprint.should eq("")
      config.server_name.should eq("Selen Server")
      config.log_level.should eq("info")
    end
  end

  describe "#whitelisted?" do
    it "allows all when whitelist is nil (field absent)" do
      make_whitelist_config(nil).whitelisted?("ANYFINGERPRINT").should be_true
    end

    it "allows all when whitelist is empty" do
      make_whitelist_config([] of String).whitelisted?("ANYFINGERPRINT").should be_true
    end

    it "allows a listed fingerprint" do
      make_whitelist_config(["ABCD1234"]).whitelisted?("ABCD1234").should be_true
    end

    it "rejects an unlisted fingerprint" do
      make_whitelist_config(["ABCD1234"]).whitelisted?("XXXX9999").should be_false
    end

    it "matches case-insensitively" do
      make_whitelist_config(["ABCD1234"]).whitelisted?("abcd1234").should be_true
    end

    it "ignores spaces in whitelist fingerprints" do
      make_whitelist_config(["AB CD 12 34"]).whitelisted?("ABCD1234").should be_true
    end

    it "ignores spaces in the input fingerprint" do
      make_whitelist_config(["ABCD1234"]).whitelisted?("AB CD 12 34").should be_true
    end

    it "supports multiple fingerprints" do
      config = make_whitelist_config(["AAAA", "BBBB", "CCCC"])
      config.whitelisted?("BBBB").should be_true
      config.whitelisted?("DDDD").should be_false
    end

    it "round-trips through YAML with a populated whitelist" do
      with_test_dir do
        path = (SELEN_TEST_DIR / "wl.yml").to_s
        File.write(path, <<-YAML)
        port: 4433
        bind: "0.0.0.0"
        max_connections: 50
        message_buffer_size: 50
        admin_fingerprint: ""
        server_name: "Test"
        log_level: "info"
        whitelist:
          - "ABCD1234"
          - "EF GH 56 78"
        YAML
        config = Selen::Server::Config.load(path)
        config.whitelisted?("ABCD1234").should be_true
        config.whitelisted?("EFGH5678").should be_true
        config.whitelisted?("ZZZZ9999").should be_false
      end
    end

    it "round-trips through YAML with an empty whitelist (open server)" do
      with_test_dir do
        path = (SELEN_TEST_DIR / "open.yml").to_s
        File.write(path, <<-YAML)
        port: 4433
        bind: "0.0.0.0"
        max_connections: 50
        message_buffer_size: 50
        admin_fingerprint: ""
        server_name: "Test"
        log_level: "info"
        whitelist: []
        YAML
        config = Selen::Server::Config.load(path)
        config.whitelisted?("ANYONE").should be_true
      end
    end
  end

  describe "#validate!" do
    it "accepts valid port numbers" do
      config = Selen::Server::Config.new
      config.port = 1
      config.validate!  # no raise

      config.port = 65535
      config.validate!  # no raise
    end

    it "rejects port 0" do
      config = Selen::Server::Config.new
      config.port = 0
      expect_raises(Selen::Server::ConfigError, /Invalid port/) do
        config.validate!
      end
    end

    it "rejects port above 65535" do
      config = Selen::Server::Config.new
      config.port = 70000
      expect_raises(Selen::Server::ConfigError, /Invalid port/) do
        config.validate!
      end
    end

    it "rejects invalid log_level" do
      config = Selen::Server::Config.new
      config.log_level = "verbose"
      expect_raises(Selen::Server::ConfigError, /log_level/) do
        config.validate!
      end
    end

    it "accepts all valid log levels" do
      config = Selen::Server::Config.new
      %w[debug info warn error].each do |level|
        config.log_level = level
        config.validate!  # no raise
      end
    end

    it "rejects non-positive max_connections" do
      config = Selen::Server::Config.new
      config.max_connections = 0
      expect_raises(Selen::Server::ConfigError, /max_connections/) do
        config.validate!
      end
    end

    it "rejects non-positive message_buffer_size" do
      config = Selen::Server::Config.new
      config.message_buffer_size = 0
      expect_raises(Selen::Server::ConfigError, /message_buffer_size/) do
        config.validate!
      end
    end
  end

  describe ".write_default" do
    it "creates a config file at the given path" do
      with_test_dir do
        path = (SELEN_TEST_DIR / "server_default.yml").to_s
        Selen::Server::Config.write_default(path)
        File.exists?(path).should be_true
        content = File.read(path)
        content.includes?("port:").should be_true
      end
    end
  end
end
