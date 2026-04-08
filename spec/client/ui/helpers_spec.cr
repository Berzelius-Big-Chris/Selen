require "../../spec_helper"
require "../../../src/selen/client/ui/helpers"

describe Selen::Client::UI::Helpers do
  describe ".printable?" do
    it "accepts regular letters and digits" do
      Selen::Client::UI::Helpers.printable?('a').should be_true
      Selen::Client::UI::Helpers.printable?('Z').should be_true
      Selen::Client::UI::Helpers.printable?('5').should be_true
    end

    it "accepts space (ord 32)" do
      Selen::Client::UI::Helpers.printable?(' ').should be_true
    end

    it "accepts punctuation and symbols" do
      Selen::Client::UI::Helpers.printable?('!').should be_true
      Selen::Client::UI::Helpers.printable?('/').should be_true
      Selen::Client::UI::Helpers.printable?('@').should be_true
    end

    it "rejects NUL (0)" do
      Selen::Client::UI::Helpers.printable?(0.chr).should be_false
    end

    it "rejects control characters below space" do
      (1..31).each do |ord|
        Selen::Client::UI::Helpers.printable?(ord.chr).should be_false
      end
    end

    it "rejects DEL (127)" do
      Selen::Client::UI::Helpers.printable?(127.chr).should be_false
    end
  end
end
