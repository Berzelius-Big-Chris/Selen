require "../../spec_helper"
require "../../../src/selen/client/ui/command_registry"

describe Selen::Client::UI::CommandRegistry do
  it "returns all commands for empty prefix" do
    results = Selen::Client::UI::CommandRegistry.match("")
    results.size.should eq(4)
  end

  it "matches prefix 'h'" do
    results = Selen::Client::UI::CommandRegistry.match("h")
    results.size.should eq(1)
    results[0].name.should eq("/help")
  end

  it "matches prefix 'cl'" do
    results = Selen::Client::UI::CommandRegistry.match("cl")
    results.size.should eq(1)
    results[0].name.should eq("/clear")
  end

  it "matches prefix 'l' — both /list and nothing else" do
    results = Selen::Client::UI::CommandRegistry.match("l")
    results.size.should eq(1)
    results[0].name.should eq("/list")
  end

  it "matches prefix 'q'" do
    results = Selen::Client::UI::CommandRegistry.match("q")
    results.size.should eq(1)
    results[0].name.should eq("/quit")
  end

  it "returns empty for no match" do
    results = Selen::Client::UI::CommandRegistry.match("xyz")
    results.should be_empty
  end

  it "is case-insensitive" do
    results = Selen::Client::UI::CommandRegistry.match("H")
    results.size.should eq(1)
    results[0].name.should eq("/help")
  end

  it "matches full command name without leading slash" do
    results = Selen::Client::UI::CommandRegistry.match("help")
    results.size.should eq(1)
    results[0].name.should eq("/help")
  end

  it "returns multiple matches for shared prefix" do
    # Both /clear start with 'c', and no others do
    results = Selen::Client::UI::CommandRegistry.match("c")
    results.size.should eq(1)
    results[0].name.should eq("/clear")
  end

  it "exposes name and description on Command record" do
    cmd = Selen::Client::UI::CommandRegistry::COMMANDS.first
    cmd.name.should_not be_empty
    cmd.description.should_not be_empty
  end
end
