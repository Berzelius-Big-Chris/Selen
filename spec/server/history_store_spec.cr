require "../spec_helper"
require "../../src/selen/server/history_store"

describe Selen::Server::HistoryStore do
  before_each do
    # Ensure a clean state — delete any leftover history file
    path = Selen::Server::HistoryStore.history_file.to_s
    File.delete(path) if File.exists?(path)
    tmp = "#{path}.tmp"
    File.delete(tmp) if File.exists?(tmp)
  end

  it "returns empty array when no file exists" do
    result = Selen::Server::HistoryStore.load
    result.should be_empty
  end

  it "roundtrips messages through save and load" do
    msgs = [
      create_test_message("alice", "hello"),
      create_test_message("bob", "world"),
    ]
    Selen::Server::HistoryStore.save(msgs)
    loaded = Selen::Server::HistoryStore.load
    loaded.size.should eq(2)
    loaded[0].sender_nick.should eq("alice")
    loaded[0].payload.encrypted_body.should eq("hello")
    loaded[1].sender_nick.should eq("bob")
    loaded[1].payload.encrypted_body.should eq("world")
  end

  it "saves an empty array without error" do
    Selen::Server::HistoryStore.save([] of Selen::Protocol::ChatMessage)
    loaded = Selen::Server::HistoryStore.load
    loaded.should be_empty
  end

  it "overwrites the previous file on subsequent save" do
    Selen::Server::HistoryStore.save([create_test_message("alice", "first")])
    Selen::Server::HistoryStore.save([create_test_message("bob", "second")])
    loaded = Selen::Server::HistoryStore.load
    loaded.size.should eq(1)
    loaded[0].sender_nick.should eq("bob")
  end

  it "returns empty array and does not raise on corrupt JSON" do
    FileUtils.mkdir_p(Selen.selen_dir.to_s)
    File.write(Selen::Server::HistoryStore.history_file.to_s, "not valid json at all {{{{")
    result = Selen::Server::HistoryStore.load
    result.should be_empty
  end

  it "returns empty array when version does not match" do
    FileUtils.mkdir_p(Selen.selen_dir.to_s)
    File.write(Selen::Server::HistoryStore.history_file.to_s,
      {version: 999, messages: [] of String}.to_json)
    result = Selen::Server::HistoryStore.load
    result.should be_empty
  end

  it "deletes the history file and subsequent load returns empty" do
    Selen::Server::HistoryStore.save([create_test_message])
    Selen::Server::HistoryStore.delete
    File.exists?(Selen::Server::HistoryStore.history_file.to_s).should be_false
    Selen::Server::HistoryStore.load.should be_empty
  end

  it "leaves no .tmp file after a successful save" do
    Selen::Server::HistoryStore.save([create_test_message])
    tmp = "#{Selen::Server::HistoryStore.history_file}.tmp"
    File.exists?(tmp).should be_false
  end
end
