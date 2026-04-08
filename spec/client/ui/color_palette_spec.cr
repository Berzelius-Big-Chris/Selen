require "../../spec_helper"
require "../../../src/selen/client/ui/theme"

describe "Selen::Client::UI::Theme::NAME_COLORS" do
  it "has unique names" do
    names = Selen::Client::UI::Theme::NAME_COLORS.map { |c| c[:name] }
    names.uniq.size.should eq(names.size)
  end

  it "has unique codes" do
    codes = Selen::Client::UI::Theme::NAME_COLORS.map { |c| c[:code] }
    codes.uniq.size.should eq(codes.size)
  end

  it "can look up by code 2 and get name 'green'" do
    entry = Selen::Client::UI::Theme::NAME_COLORS.find { |c| c[:code] == 2 }
    entry.should_not be_nil
    entry.not_nil![:name].should eq("green")
  end

  it "can look up by name 'cyan' and get code 6" do
    entry = Selen::Client::UI::Theme::NAME_COLORS.find { |c| c[:name] == "cyan" }
    entry.should_not be_nil
    entry.not_nil![:code].should eq(6)
  end

  it "can look up by code 1 and get name 'red'" do
    entry = Selen::Client::UI::Theme::NAME_COLORS.find { |c| c[:code] == 1 }
    entry.not_nil![:name].should eq("red")
  end

  it "all codes are valid ANSI color codes (1-7)" do
    Selen::Client::UI::Theme::NAME_COLORS.each do |c|
      (1..7).should contain(c[:code])
    end
  end

  it "has exactly 7 entries (ANSI codes 1-7)" do
    Selen::Client::UI::Theme::NAME_COLORS.size.should eq(7)
  end

  it "color_tag returns correct tag for known code" do
    Selen::Client::UI::Theme.color_tag(6).should eq("cyan")
    Selen::Client::UI::Theme.color_tag(1).should eq("red")
    Selen::Client::UI::Theme.color_tag(2).should eq("green")
  end

  it "color_tag returns 'white' for unknown code" do
    Selen::Client::UI::Theme.color_tag(99).should eq("white")
  end

  it "color_name returns correct name for known code" do
    Selen::Client::UI::Theme.color_name(6).should eq("cyan")
    Selen::Client::UI::Theme.color_name(2).should eq("green")
    Selen::Client::UI::Theme.color_name(1).should eq("red")
  end

  it "color_name and color_tag agree for all palette codes" do
    Selen::Client::UI::Theme::NAME_COLORS.each do |entry|
      code = entry[:code]
      name = entry[:name]
      Selen::Client::UI::Theme.color_tag(code).should eq(name)
      Selen::Client::UI::Theme.color_name(code).should eq(name)
    end
  end
end
