require "../../spec_helper"
require "../../../src/selen/client/ui/message_formatter"

describe Selen::Client::UI::MessageFormatter do
  it "formats a user message with nick, time, and body" do
    formatted = Selen::Client::UI::MessageFormatter.format_message(
      "alice", 6, Time.utc(2025, 1, 15, 10, 31, 0), "Hello!"
    )
    formatted.should contain("alice")
    formatted.should contain("10:31")
    formatted.should contain("Hello!")
  end

  it "includes color tags for user message" do
    formatted = Selen::Client::UI::MessageFormatter.format_message(
      "bob", 1, Time.utc(2025, 1, 15, 12, 0, 0), "hi"
    )
    # color 1 = red
    formatted.should contain("{red-fg}")
    formatted.should contain("{/red-fg}")
  end

  it "formats a system event with em-dash delimiters" do
    formatted = Selen::Client::UI::MessageFormatter.format_system_event("alice joined")
    formatted.should contain("──")
    formatted.should contain("alice joined")
  end

  it "wraps system event in gray tags" do
    formatted = Selen::Client::UI::MessageFormatter.format_system_event("test")
    formatted.should contain("{gray-fg}")
    formatted.should contain("{/gray-fg}")
  end

  it "formats an undecryptable message" do
    formatted = Selen::Client::UI::MessageFormatter.format_undecryptable
    formatted.should contain("encrypted")
    formatted.should contain("before you joined")
  end

  it "formats user list with (you) for self" do
    users = [
      {nick: "alice", color: 6, is_self: true},
      {nick: "bob",   color: 1, is_self: false},
    ]
    formatted = Selen::Client::UI::MessageFormatter.format_user_list(users)
    formatted.should contain("alice")
    formatted.should contain("(you)")
    formatted.should contain("bob")
  end

  it "does not add (you) to non-self users" do
    users = [
      {nick: "alice", color: 6, is_self: true},
      {nick: "bob",   color: 1, is_self: false},
    ]
    formatted = Selen::Client::UI::MessageFormatter.format_user_list(users)
    # bob should NOT be followed by (you)
    bob_idx  = formatted.index("bob").not_nil!
    you_after_bob = formatted[bob_idx..].includes?("(you)")
    you_after_bob.should be_false
  end

  it "includes user count in list header" do
    users = [
      {nick: "alice", color: 6, is_self: true},
      {nick: "bob",   color: 1, is_self: false},
    ]
    formatted = Selen::Client::UI::MessageFormatter.format_user_list(users)
    formatted.should contain("2")
  end

  it "sorts user list alphabetically" do
    users = [
      {nick: "zoe",   color: 6, is_self: false},
      {nick: "alice", color: 1, is_self: false},
    ]
    formatted = Selen::Client::UI::MessageFormatter.format_user_list(users)
    alice_idx = formatted.index("alice").not_nil!
    zoe_idx   = formatted.index("zoe").not_nil!
    alice_idx.should be < zoe_idx
  end

  it "resolves color tags for known codes" do
    Selen::Client::UI::MessageFormatter.color_tag(6).should eq("cyan")
    Selen::Client::UI::MessageFormatter.color_tag(1).should eq("red")
    Selen::Client::UI::MessageFormatter.color_tag(2).should eq("green")
  end

  it "returns white for unknown color codes" do
    Selen::Client::UI::MessageFormatter.color_tag(999).should eq("white")
  end
end
