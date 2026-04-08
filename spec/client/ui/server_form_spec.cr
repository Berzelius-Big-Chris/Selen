require "../../spec_helper"
require "../../../src/selen/client/ui/server_form_validator"

describe Selen::Client::UI::ServerFormValidator do
  it "accepts valid input" do
    result = Selen::Client::UI::ServerFormValidator.validate("My Server", "192.168.1.1", "4433")
    result.valid?.should be_true
    result.name.should eq("My Server")
    result.host.should eq("192.168.1.1")
    result.port.should eq(4433)
  end

  it "rejects empty name" do
    result = Selen::Client::UI::ServerFormValidator.validate("", "192.168.1.1", "4433")
    result.valid?.should be_false
    result.error.should contain("name")
  end

  it "rejects whitespace-only name" do
    result = Selen::Client::UI::ServerFormValidator.validate("   ", "192.168.1.1", "4433")
    result.valid?.should be_false
  end

  it "rejects empty host" do
    result = Selen::Client::UI::ServerFormValidator.validate("My Server", "", "4433")
    result.valid?.should be_false
    result.error.should contain("host")
  end

  it "rejects port out of range — 0" do
    Selen::Client::UI::ServerFormValidator.validate("S", "h", "0").valid?.should be_false
  end

  it "rejects port out of range — 70000" do
    Selen::Client::UI::ServerFormValidator.validate("S", "h", "70000").valid?.should be_false
  end

  it "rejects non-numeric port" do
    Selen::Client::UI::ServerFormValidator.validate("S", "h", "abc").valid?.should be_false
  end

  it "defaults empty port to 4433" do
    result = Selen::Client::UI::ServerFormValidator.validate("My Server", "192.168.1.1", "")
    result.valid?.should be_true
    result.port.should eq(4433)
  end

  it "defaults whitespace-only port to 4433" do
    result = Selen::Client::UI::ServerFormValidator.validate("My Server", "192.168.1.1", "  ")
    result.valid?.should be_true
    result.port.should eq(4433)
  end

  it "accepts port at lower boundary (1)" do
    Selen::Client::UI::ServerFormValidator.validate("S", "h", "1").valid?.should be_true
  end

  it "accepts port at upper boundary (65535)" do
    Selen::Client::UI::ServerFormValidator.validate("S", "h", "65535").valid?.should be_true
  end

  it "strips leading/trailing whitespace from name and host" do
    result = Selen::Client::UI::ServerFormValidator.validate("  Server  ", "  host.com  ", "80")
    result.valid?.should be_true
    result.name.should eq("Server")
    result.host.should eq("host.com")
  end

  it "error is empty string on success" do
    result = Selen::Client::UI::ServerFormValidator.validate("S", "h", "8080")
    result.error.should eq("")
  end
end
