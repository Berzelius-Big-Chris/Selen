require "../spec_helper"
require "../../src/selen/crypto/keyring"

# Keyring unit tests use add_local (no GPG calls) to test the data-structure
# behaviour in isolation. Integration tests for the add/import path are in
# pgp_spec.cr where the full GPG stack is exercised.

describe Selen::Crypto::Keyring do
  describe "#add_local and #get" do
    it "adds a key and retrieves it by fingerprint" do
      kr = Selen::Crypto::Keyring.new
      kr.add_local("ABCD1234", "alice", 6, "armored_key")
      entry = kr.get("ABCD1234")
      entry.should_not be_nil
      entry.not_nil!.nickname.should eq("alice")
      entry.not_nil!.name_color.should eq(6)
      entry.not_nil!.armored_public_key.should eq("armored_key")
    end

    it "is case-insensitive for fingerprint lookup" do
      kr = Selen::Crypto::Keyring.new
      kr.add_local("abcd1234", "alice", 6, "key")
      kr.get("ABCD1234").should_not be_nil
      kr.get("abcd1234").should_not be_nil
    end

    it "returns nil for unknown fingerprint" do
      kr = Selen::Crypto::Keyring.new
      kr.get("UNKNOWN").should be_nil
    end
  end

  describe "#remove" do
    it "removes a key and it is no longer found" do
      kr = Selen::Crypto::Keyring.new
      kr.add_local("FP123", "charlie", 3, "key")
      kr.remove("FP123")
      kr.get("FP123").should be_nil
    end

    it "is a no-op for unknown fingerprint" do
      kr = Selen::Crypto::Keyring.new
      kr.remove("NONEXISTENT")  # Should not raise
      kr.size.should eq(0)
    end
  end

  describe "#has?" do
    it "returns true for known fingerprint" do
      kr = Selen::Crypto::Keyring.new
      kr.add_local("FP1", "alice", 6, "key")
      kr.has?("FP1").should be_true
    end

    it "returns false for unknown fingerprint" do
      kr = Selen::Crypto::Keyring.new
      kr.has?("FP_UNKNOWN").should be_false
    end
  end

  describe "no duplication on re-add" do
    it "does not duplicate when same fingerprint added twice via add_local" do
      kr = Selen::Crypto::Keyring.new
      kr.add_local("FP1", "alice", 6, "key_v1")
      kr.add_local("FP1", "alice_updated", 2, "key_v2")
      kr.size.should eq(1)
      entry = kr.get("FP1")
      # The second add_local overwrites
      entry.not_nil!.nickname.should eq("alice_updated")
    end
  end

  describe "#fingerprints" do
    it "returns all stored fingerprints" do
      kr = Selen::Crypto::Keyring.new
      kr.add_local("FP1", "alice", 6, "key1")
      kr.add_local("FP2", "bob", 2, "key2")
      kr.add_local("FP3", "charlie", 3, "key3")
      fps = kr.fingerprints
      fps.size.should eq(3)
      fps.should contain("FP1")
      fps.should contain("FP2")
      fps.should contain("FP3")
    end
  end

  describe "#all" do
    it "returns all entries" do
      kr = Selen::Crypto::Keyring.new
      kr.add_local("FP1", "alice", 6, "key1")
      kr.add_local("FP2", "bob", 2, "key2")
      all = kr.all
      all.size.should eq(2)
    end
  end

  describe "#size" do
    it "tracks the number of entries" do
      kr = Selen::Crypto::Keyring.new
      kr.size.should eq(0)
      kr.add_local("FP1", "alice", 6, "key1")
      kr.size.should eq(1)
      kr.add_local("FP2", "bob", 2, "key2")
      kr.size.should eq(2)
      kr.remove("FP1")
      kr.size.should eq(1)
    end
  end

  describe "thread safety" do
    it "handles concurrent adds and removes without crashing" do
      kr = Selen::Crypto::Keyring.new
      done = Channel(Nil).new(40)

      10.times do |i|
        spawn do
          kr.add_local("CONCURRENT_FP#{i}", "user#{i}", i % 8, "key#{i}")
          done.send(nil)
        end
      end

      10.times do |i|
        spawn do
          sleep 0.001.seconds
          kr.remove("CONCURRENT_FP#{i}")
          done.send(nil)
        end
      end

      20.times { done.receive }
      # No crash = success; size is somewhere between 0 and 10
      kr.size.should be >= 0
      kr.size.should be <= 10
    end
  end
end
