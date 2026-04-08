require "../spec_helper"
require "../../src/selen/client/config"

describe Selen::Client::Config do
  describe ".load" do
    it "loads a valid client YAML config" do
      with_test_dir do
        path = (SELEN_TEST_DIR / "client.yml").to_s
        File.write(path, <<-YAML)
        nickname: "alice"
        name_color: 6
        pgp_fingerprint: "ABCD1234EFGH5678"
        servers:
          - name: "Local Dev"
            host: "127.0.0.1"
            port: 4433
          - name: "Remote"
            host: "10.0.0.1"
            port: 9000
        YAML

        config = Selen::Client::Config.load(path)
        config.nickname.should eq("alice")
        config.name_color.should eq(6)
        config.pgp_fingerprint.should eq("ABCD1234EFGH5678")
        config.servers.size.should eq(2)
        config.servers[0].name.should eq("Local Dev")
        config.servers[0].host.should eq("127.0.0.1")
        config.servers[0].port.should eq(4433)
        config.servers[1].port.should eq(9000)
      end
    end

    it "raises ConfigError when file does not exist" do
      expect_raises(Selen::Client::ConfigError, /not found/) do
        Selen::Client::Config.load("/nonexistent/client.yml")
      end
    end

    it "raises ConfigError on invalid YAML" do
      with_test_dir do
        path = (SELEN_TEST_DIR / "bad_client.yml").to_s
        File.write(path, "nickname: [broken: yaml:")
        expect_raises(Selen::Client::ConfigError, /Invalid YAML/) do
          Selen::Client::Config.load(path)
        end
      end
    end

    it "accepts empty server list" do
      with_test_dir do
        path = (SELEN_TEST_DIR / "client.yml").to_s
        File.write(path, <<-YAML)
        nickname: "bob"
        name_color: 2
        pgp_fingerprint: "FP123"
        servers: []
        YAML

        config = Selen::Client::Config.load(path)
        config.servers.should be_empty
      end
    end
  end

  describe ".load_or_default" do
    it "returns default config when file does not exist" do
      config = Selen::Client::Config.load_or_default("/nonexistent/client.yml")
      config.nickname.should eq("user")
      config.name_color.should eq(Selen::Client::Config::DEFAULT_COLOR)
      config.servers.should be_empty
    end
  end

  describe "defaults" do
    it "uses correct default values" do
      config = Selen::Client::Config.new
      config.nickname.should eq("user")
      config.name_color.should eq(Selen::Client::Config::DEFAULT_COLOR)
      config.pgp_fingerprint.should eq("")
      config.servers.should be_empty
    end
  end

  describe "#normalize!" do
    it "resets invalid name_color to default" do
      config = Selen::Client::Config.new
      config.name_color = 999
      config.normalize!
      config.name_color.should eq(Selen::Client::Config::DEFAULT_COLOR)
    end

    it "keeps valid name_color unchanged" do
      config = Selen::Client::Config.new
      config.name_color = 2
      config.normalize!
      config.name_color.should eq(2)
    end

    it "resets empty nickname to 'user'" do
      config = Selen::Client::Config.new
      config.nickname = "   "
      config.normalize!
      config.nickname.should eq("user")
    end
  end

  describe "#save and reload" do
    it "persists config to disk and reloads correctly" do
      with_test_dir do
        path = (SELEN_TEST_DIR / "client_save.yml").to_s
        config = Selen::Client::Config.new
        config.nickname = "charlie"
        config.name_color = 3
        config.pgp_fingerprint = "FP_SAVED"
        config.add_server("My Server", "192.168.1.1", 4433)
        config.save(path)

        reloaded = Selen::Client::Config.load(path)
        reloaded.nickname.should eq("charlie")
        reloaded.name_color.should eq(3)
        reloaded.pgp_fingerprint.should eq("FP_SAVED")
        reloaded.servers.size.should eq(1)
        reloaded.servers[0].name.should eq("My Server")
        reloaded.servers[0].host.should eq("192.168.1.1")
        reloaded.servers[0].port.should eq(4433)
      end
    end
  end

  describe "#add_server" do
    it "appends a server to the list" do
      config = Selen::Client::Config.new
      config.add_server("Test", "localhost", 1234)
      config.servers.size.should eq(1)
      config.servers[0].name.should eq("Test")
      config.servers[0].host.should eq("localhost")
      config.servers[0].port.should eq(1234)
    end
  end

  describe "#next_color" do
    it "cycles through the color palette" do
      config = Selen::Client::Config.new
      config.name_color = Selen::Client::Config::COLOR_PALETTE.first

      first = config.name_color
      config.next_color
      config.name_color.should_not eq(first)
    end

    it "wraps around after the last color" do
      config = Selen::Client::Config.new
      palette = Selen::Client::Config::COLOR_PALETTE
      config.name_color = palette.last
      config.next_color
      config.name_color.should eq(palette.first)
    end
  end

  describe "#color_name" do
    it "returns the name for a known color code" do
      config = Selen::Client::Config.new
      config.name_color = 6
      config.color_name.should eq("cyan")
    end

    it "returns a fallback for unknown code" do
      config = Selen::Client::Config.new
      config.name_color = 200
      config.color_name.should contain("200")
    end
  end

  describe "COLOR_PALETTE" do
    it "includes expected colors" do
      Selen::Client::Config::COLOR_PALETTE.should contain(1)   # red
      Selen::Client::Config::COLOR_PALETTE.should contain(6)   # cyan
      Selen::Client::Config::COLOR_PALETTE.should contain(214) # orange
    end
  end
end
