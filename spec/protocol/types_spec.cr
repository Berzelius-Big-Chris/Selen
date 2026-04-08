require "../spec_helper"
require "../../src/selen/protocol/types"

describe Selen::Protocol::MessageType do
  describe ".from_string" do
    it "parses HANDSHAKE" do
      Selen::Protocol::MessageType.from_string("HANDSHAKE").should eq(Selen::Protocol::MessageType::HANDSHAKE)
    end

    it "parses WELCOME" do
      Selen::Protocol::MessageType.from_string("WELCOME").should eq(Selen::Protocol::MessageType::WELCOME)
    end

    it "parses KEY_ANNOUNCE" do
      Selen::Protocol::MessageType.from_string("KEY_ANNOUNCE").should eq(Selen::Protocol::MessageType::KEY_ANNOUNCE)
    end

    it "parses USER_LIST" do
      Selen::Protocol::MessageType.from_string("USER_LIST").should eq(Selen::Protocol::MessageType::USER_LIST)
    end

    it "parses MESSAGE" do
      Selen::Protocol::MessageType.from_string("MESSAGE").should eq(Selen::Protocol::MessageType::MESSAGE)
    end

    it "parses HISTORY" do
      Selen::Protocol::MessageType.from_string("HISTORY").should eq(Selen::Protocol::MessageType::HISTORY)
    end

    it "parses CLEAR" do
      Selen::Protocol::MessageType.from_string("CLEAR").should eq(Selen::Protocol::MessageType::CLEAR)
    end

    it "parses CLEAR_ACK" do
      Selen::Protocol::MessageType.from_string("CLEAR_ACK").should eq(Selen::Protocol::MessageType::CLEAR_ACK)
    end

    it "parses ERROR" do
      Selen::Protocol::MessageType.from_string("ERROR").should eq(Selen::Protocol::MessageType::ERROR)
    end

    it "parses PING" do
      Selen::Protocol::MessageType.from_string("PING").should eq(Selen::Protocol::MessageType::PING)
    end

    it "parses PONG" do
      Selen::Protocol::MessageType.from_string("PONG").should eq(Selen::Protocol::MessageType::PONG)
    end

    it "is case-insensitive" do
      Selen::Protocol::MessageType.from_string("message").should eq(Selen::Protocol::MessageType::MESSAGE)
      Selen::Protocol::MessageType.from_string("Ping").should eq(Selen::Protocol::MessageType::PING)
    end

    it "returns nil for unknown strings" do
      Selen::Protocol::MessageType.from_string("UNKNOWN").should be_nil
      Selen::Protocol::MessageType.from_string("").should be_nil
      Selen::Protocol::MessageType.from_string("FOO_BAR").should be_nil
    end
  end

  describe "#to_s" do
    it "returns uppercase string" do
      Selen::Protocol::MessageType::MESSAGE.to_s.should eq("MESSAGE")
      Selen::Protocol::MessageType::KEY_ANNOUNCE.to_s.should eq("KEY_ANNOUNCE")
      Selen::Protocol::MessageType::CLEAR_ACK.to_s.should eq("CLEAR_ACK")
    end
  end

  it "covers all values" do
    all_types = %w[HANDSHAKE WELCOME KEY_ANNOUNCE USER_LIST MESSAGE HISTORY CLEAR CLEAR_ACK ERROR PING PONG]
    all_types.each do |t|
      Selen::Protocol::MessageType.from_string(t).should_not be_nil
    end
  end
end
