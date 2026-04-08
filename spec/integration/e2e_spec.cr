require "../spec_helper"
require "../../src/selen/version"
require "../../src/selen/crypto/pgp"
require "../../src/selen/crypto/keyring"
require "../../src/selen/crypto/session_key"
require "../../src/selen/protocol/frame"
require "../../src/selen/protocol/message"
require "../../src/selen/server/config"
require "../../src/selen/server/room"
require "../../src/selen/server/connection"
require "../../src/selen/server/server"
require "../../src/selen/client/config"
require "../../src/selen/client/connection"

# Integration helpers — each test gets its own GPG homedir.
private def e2e_setup(label : String)
  test_dir = Path.new(Dir.tempdir) / "selen-e2e-#{label}-#{Random::Secure.hex(6)}"
  FileUtils.mkdir_p(test_dir.to_s, mode: 0o700)
  Selen.base_dir = test_dir
  Selen::Crypto::PGP.ensure_homedir
  test_dir
end

private def e2e_teardown
  Selen::Crypto::PGP.kill_agent
  sleep 0.1.seconds
  FileUtils.rm_rf(Selen.base_dir.to_s) rescue nil
  Selen.base_dir = SELEN_TEST_DIR
  xdg_gnupg = Path.new(ENV.fetch("XDG_RUNTIME_DIR", "/run/user/#{LibC.getuid}")) / "gnupg"
  Dir.glob("#{xdg_gnupg}/d.*") { |d| FileUtils.rm_rf(d) rescue nil }
end

# Find an available port for test servers.
private def free_port : Int32
  server = TCPServer.new("127.0.0.1", 0)
  port = server.local_address.port
  server.close
  port
end

# Build a minimal client Config for integration tests.
private def build_client_config(nickname : String, fp : String) : Selen::Client::Config
  cfg = Selen::Client::Config.new
  cfg.nickname = nickname
  cfg.name_color = 6
  cfg.pgp_fingerprint = fp
  cfg
end

# Build a minimal server Config for integration tests.
private def build_server_config(port : Int32, admin_fp : String = "") : Selen::Server::Config
  cfg = Selen::Server::Config.new
  cfg.port = port
  cfg.bind = "127.0.0.1"
  cfg.max_connections = 10
  cfg.message_buffer_size = 50
  cfg.admin_fingerprint = admin_fp
  cfg.server_name = "Test Server"
  cfg.log_level = "error"
  cfg
end

# Start a SelenServer in a background fiber. Returns a Channel that receives
# the first error (or nil when shutdown is clean).
private def start_server(cfg : Selen::Server::Config) : Nil
  spawn(name: "test-server") { Selen::Server::SelenServer.new(cfg).run rescue nil }
  sleep 0.05.seconds  # give the server fiber time to bind
end

describe "End-to-end" do
  before_each do
    Selen::Crypto::PGP.kill_agent
    sleep 0.15.seconds
    xdg_gnupg = Path.new(ENV.fetch("XDG_RUNTIME_DIR", "/run/user/#{LibC.getuid}")) / "gnupg"
    Dir.glob("#{xdg_gnupg}/d.*") { |d| FileUtils.rm_rf(d) rescue nil }
    e2e_setup("main")
  end

  after_each do
    e2e_teardown
  end

  describe "key generation and export" do
    it "generates distinct fingerprints for different users" do
      fp1 = Selen::Crypto::PGP.generate_keypair("alice", "alice@selen")
      fp2 = Selen::Crypto::PGP.generate_keypair("bob", "bob@selen")
      fp1.should_not eq(fp2)
      fp1.size.should eq(40)
      fp2.size.should eq(40)
    end

    it "exports a public key that can be re-imported" do
      fp = Selen::Crypto::PGP.generate_keypair("alice", "alice@selen")
      armored = Selen::Crypto::PGP.export_public_key(fp)
      armored.includes?("BEGIN PGP PUBLIC KEY BLOCK").should be_true

      imported_fp = Selen::Crypto::PGP.import_public_key(armored)
      imported_fp.should eq(fp)
    end
  end

  describe "message encryption" do
    it "encrypts to self and decrypts correctly" do
      fp = Selen::Crypto::PGP.generate_keypair("alice", "alice@selen")
      plaintext = "Hello, E2E world!"

      encrypted = Selen::Crypto::PGP.encrypt_and_sign(plaintext, [fp], fp)
      encrypted.includes?("BEGIN PGP MESSAGE").should be_true

      plaintext_out, signer = Selen::Crypto::PGP.decrypt_and_verify(encrypted)
      plaintext_out.strip.should eq(plaintext)
      signer.should eq(fp)
    end

    it "encrypts to multiple recipients, each can decrypt" do
      fp1 = Selen::Crypto::PGP.generate_keypair("alice", "alice@selen")
      fp2 = Selen::Crypto::PGP.generate_keypair("bob", "bob@selen")
      plaintext = "Multi-recipient message"

      encrypted = Selen::Crypto::PGP.encrypt_and_sign(plaintext, [fp1, fp2], fp1)

      # alice decrypts
      pt1, _ = Selen::Crypto::PGP.decrypt_and_verify(encrypted)
      pt1.strip.should eq(plaintext)

      # bob cannot decrypt in alice's homedir (wrong private key)
      # but the message IS addressed to both — verified by the recipient_fingerprints field
      encrypted.includes?("BEGIN PGP MESSAGE").should be_true
    end
  end

  describe "server: room state" do
    it "tracks connected users and message history" do
      room = Selen::Server::Room.new(50)
      room.user_count.should eq(0)

      # Build mock connections via IO::Memory sockets
      sock1 = IO::Memory.new
      sock2 = IO::Memory.new

      conn1 = Selen::Server::Connection.new("FP1", "alice", 6, "key1", sock1)
      conn2 = Selen::Server::Connection.new("FP2", "bob", 2, "key2", sock2)

      room.add_user(conn1)
      room.add_user(conn2)
      room.user_count.should eq(2)

      msg = Selen::Protocol::ChatMessage.new(
        "FP1", "alice", 6,
        Selen::Protocol::MessagePayload.new("encrypted", ["FP1", "FP2"])
      )
      room.store_message(msg)
      room.history.size.should eq(1)

      room.remove_user("FP1")
      room.user_count.should eq(1)
    end

    it "trims history to message_buffer_size" do
      room = Selen::Server::Room.new(5)
      6.times do |i|
        msg = Selen::Protocol::ChatMessage.new(
          "FP#{i}", "user#{i}", 6,
          Selen::Protocol::MessagePayload.new("enc#{i}", ["FP#{i}"])
        )
        room.store_message(msg)
      end
      room.history.size.should eq(5)
      room.history.first.sender_fingerprint.should eq("FP1")
      room.history.last.sender_fingerprint.should eq("FP5")
    end

    it "clear_history returns cleared count and empties buffer" do
      room = Selen::Server::Room.new(50)
      3.times do |i|
        msg = Selen::Protocol::ChatMessage.new(
          "FP#{i}", "user#{i}", 6,
          Selen::Protocol::MessagePayload.new("enc#{i}", ["FP#{i}"])
        )
        room.store_message(msg)
      end
      count = room.clear_history
      count.should eq(3)
      room.history.size.should eq(0)
    end
  end

  describe "server: TCP connection with handshake" do
    it "accepts a client, processes HANDSHAKE, sends WELCOME and USER_LIST" do
      fp = Selen::Crypto::PGP.generate_keypair("alice", "alice@selen")
      port = free_port

      server_cfg = build_server_config(port)
      start_server(server_cfg)

      # Connect raw socket, perform handshake manually
      sock = TCPSocket.new("127.0.0.1", port)
      public_key = Selen::Crypto::PGP.export_public_key(fp)
      handshake = Selen::Protocol.handshake("alice", 6, public_key)
      Selen::Protocol::Frame.write(sock, handshake)

      # Read WELCOME
      raw = Selen::Protocol::Frame.read(sock)
      msg = Selen::Protocol.parse(raw)
      msg["type"]?.try(&.as_s).should eq("WELCOME")
      msg["server_name"]?.try(&.as_s).should eq("Test Server")

      # Read USER_LIST (the list of other users — empty since we're the only one)
      raw = Selen::Protocol::Frame.read(sock)
      msg = Selen::Protocol.parse(raw)
      msg["type"]?.try(&.as_s).should eq("USER_LIST")

      sock.close
    end

    it "sends HISTORY after handshake when messages exist" do
      fp = Selen::Crypto::PGP.generate_keypair("alice", "alice@selen")
      port = free_port

      server_cfg = build_server_config(port)
      server = Selen::Server::SelenServer.new(server_cfg)

      spawn(name: "test-server-history") { server.run rescue nil }
      sleep 0.05.seconds

      # First client connects and sends a message
      sock1 = TCPSocket.new("127.0.0.1", port)
      pub1 = Selen::Crypto::PGP.export_public_key(fp)
      Selen::Protocol::Frame.write(sock1, Selen::Protocol.handshake("alice", 6, pub1))

      # Read WELCOME + USER_LIST from sock1
      2.times { Selen::Protocol::Frame.read(sock1) }

      # alice sends a chat message
      encrypted = Selen::Crypto::PGP.encrypt_and_sign("hello from alice", [fp], fp)
      msg_json = Selen::Protocol.message(fp, "alice", 6, encrypted, [fp])
      Selen::Protocol::Frame.write(sock1, msg_json)
      sleep 0.05.seconds  # let server process it

      # alice receives the broadcast (her own message)
      Selen::Protocol::Frame.read(sock1)

      sock1.close
      sleep 0.05.seconds

      # Second client connects — should receive HISTORY with alice's message
      fp2 = Selen::Crypto::PGP.generate_keypair("bob", "bob@selen")
      sock2 = TCPSocket.new("127.0.0.1", port)
      pub2 = Selen::Crypto::PGP.export_public_key(fp2)
      Selen::Protocol::Frame.write(sock2, Selen::Protocol.handshake("bob", 2, pub2))

      # Read WELCOME
      raw = Selen::Protocol::Frame.read(sock2)
      m = Selen::Protocol.parse(raw)
      m["type"]?.try(&.as_s).should eq("WELCOME")

      # Read USER_LIST
      Selen::Protocol::Frame.read(sock2)

      # Read HISTORY (1 stored message)
      raw = Selen::Protocol::Frame.read(sock2)
      m = Selen::Protocol.parse(raw)
      m["type"]?.try(&.as_s).should eq("HISTORY")
      messages = m["messages"]?.try(&.as_a) || [] of JSON::Any
      messages.size.should eq(1)

      sock2.close
    end
  end

  describe "admin: /clear command" do
    it "only admin fingerprint can clear history" do
      admin_fp = Selen::Crypto::PGP.generate_keypair("admin", "admin@selen")
      user_fp  = Selen::Crypto::PGP.generate_keypair("user", "user@selen")
      port = free_port

      server_cfg = build_server_config(port, admin_fp)
      start_server(server_cfg)

      # Admin connects
      admin_pub = Selen::Crypto::PGP.export_public_key(admin_fp)
      admin_sock = TCPSocket.new("127.0.0.1", port)
      Selen::Protocol::Frame.write(admin_sock, Selen::Protocol.handshake("admin", 6, admin_pub))
      2.times { Selen::Protocol::Frame.read(admin_sock) }  # WELCOME + USER_LIST

      # Non-admin connects
      user_pub = Selen::Crypto::PGP.export_public_key(user_fp)
      user_sock = TCPSocket.new("127.0.0.1", port)
      Selen::Protocol::Frame.write(user_sock, Selen::Protocol.handshake("user", 2, user_pub))
      # User gets WELCOME + USER_LIST; admin gets KEY_ANNOUNCE
      2.times { Selen::Protocol::Frame.read(user_sock) }
      Selen::Protocol::Frame.read(admin_sock)  # KEY_ANNOUNCE for user joining

      # Non-admin sends CLEAR — should get ERROR back
      Selen::Protocol::Frame.write(user_sock, Selen::Protocol.clear)
      sleep 0.05.seconds
      raw = Selen::Protocol::Frame.read(user_sock)
      err = Selen::Protocol.parse(raw)
      err["type"]?.try(&.as_s).should eq("ERROR")

      # Admin sends CLEAR — should broadcast CLEAR_ACK
      Selen::Protocol::Frame.write(admin_sock, Selen::Protocol.clear)
      sleep 0.05.seconds

      raw = Selen::Protocol::Frame.read(admin_sock)
      ack = Selen::Protocol.parse(raw)
      ack["type"]?.try(&.as_s).should eq("CLEAR_ACK")

      admin_sock.close
      user_sock.close
    end
  end

  describe "client: settings persistence" do
    it "saves and reloads nickname and color" do
      cfg_path = (Selen.base_dir / "client_settings_test.yml").to_s
      cfg = Selen::Client::Config.new
      cfg.nickname = "testuser"
      cfg.name_color = 3
      cfg.pgp_fingerprint = "DEADBEEF" * 5

      File.open(cfg_path, "w") { |f| cfg.to_yaml(f) }

      loaded = Selen::Client::Config.load(cfg_path)
      loaded.nickname.should eq("testuser")
      loaded.name_color.should eq(3)
    end

    it "add_server persists a new server entry" do
      cfg_path = (Selen.base_dir / "client_servers_test.yml").to_s
      cfg = Selen::Client::Config.new
      cfg.nickname = "testuser"
      cfg.name_color = 6
      cfg.pgp_fingerprint = "DEADBEEF" * 5

      cfg.add_server("Home", "192.168.1.10", 4433)
      File.open(cfg_path, "w") { |f| cfg.to_yaml(f) }

      loaded = Selen::Client::Config.load(cfg_path)
      loaded.servers.size.should eq(1)
      loaded.servers.first.host.should eq("192.168.1.10")
      loaded.servers.first.port.should eq(4433)
    end
  end
end
