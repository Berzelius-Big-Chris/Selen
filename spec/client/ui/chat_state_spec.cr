require "../../spec_helper"
require "../../../src/selen/client/ui/chat_state"

describe Selen::Client::UI::ChatState do
  it "starts with empty messages, empty input, and zero scroll" do
    state = Selen::Client::UI::ChatState.new
    state.messages.should be_empty
    state.input_buffer.should eq ""
    state.scroll_position.should eq 0
  end

  it "reset clears messages, input buffer, and scroll position" do
    state = Selen::Client::UI::ChatState.new
    state.append_message("hello")
    state.set_input("partial te")
    state.set_scroll(42)

    state.reset

    state.messages.should be_empty
    state.input_buffer.should eq ""
    state.scroll_position.should eq 0
  end

  it "handle_clear_ack clears messages and scroll position" do
    state = Selen::Client::UI::ChatState.new
    state.append_message("hello")
    state.append_message("world")
    state.set_scroll(10)

    state.handle_clear_ack

    state.messages.should be_empty
    state.scroll_position.should eq 0
  end

  it "handle_clear_ack does not touch input buffer" do
    state = Selen::Client::UI::ChatState.new
    state.set_input("partial")
    state.handle_clear_ack
    state.input_buffer.should eq "partial"
  end

  it "accumulates messages between resets" do
    state = Selen::Client::UI::ChatState.new
    state.append_message("first")
    state.append_message("second")
    state.messages.size.should eq 2

    state.reset
    state.messages.should be_empty

    state.append_message("after reset")
    state.messages.size.should eq 1
    state.messages.first.should eq "after reset"
  end
end
