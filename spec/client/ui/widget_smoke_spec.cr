require "../../spec_helper"
require "../../../src/selen/client/ui/command_registry"
require "../../../src/selen/client/ui/message_formatter"

# Smoke tests that don't require a real terminal.
# These verify that the pure-logic modules are well-formed.
{% unless env("CI") %}
describe "UI Logic Smoke Tests" do
  it "CommandRegistry has exactly 4 commands" do
    Selen::Client::UI::CommandRegistry::COMMANDS.size.should eq(4)
  end

  it "all commands have a leading slash" do
    Selen::Client::UI::CommandRegistry::COMMANDS.each do |cmd|
      cmd.name.starts_with?("/").should be_true
    end
  end

  it "all commands have a non-empty description" do
    Selen::Client::UI::CommandRegistry::COMMANDS.each do |cmd|
      cmd.description.should_not be_empty
    end
  end

  it "MessageFormatter color tags are valid Crysterm color names" do
    valid = %w[red green yellow blue magenta cyan white orange]
    Selen::Client::UI::MessageFormatter::COLOR_TAGS.each_value do |tag|
      valid.includes?(tag).should be_true
    end
  end

  it "format_message output contains Crysterm tags" do
    out = Selen::Client::UI::MessageFormatter.format_message("u", 6, Time.utc, "hi")
    out.should contain("{")
    out.should contain("}")
  end
end
{% end %}
