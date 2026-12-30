require "../../spec_helper"

Spectator.describe Termify::ANSI::Hyperlink do
  # The address in the sequence for *url*.
  def address(url : String) : String
    Termify::ANSI::Hyperlink.open(url).sub(/\A\e\]8;id=\w+;/, "").rchop("\e\\")
  end

  it "is the address as it was, for any that is valid" do
    expect(address("https://a.b/c?d=e&f#g%20")).to eq("https://a.b/c?d=e&f#g%20")
  end

  it "encodes what could end the sequence, and what is not ASCII" do
    expect(address("http://a/\e\\\a \n漢")).to eq("http://a/%1B\\%07%20%0A%E6%BC%A2")
  end

  it "has the same id for the same address, and another for another" do
    ids = {"http://a", "http://b", "http://a"}.map { |url| Termify::ANSI::Hyperlink.open(url)[/id=\w+/] }
    expect({ids[0] == ids[2], ids[0] == ids[1]}).to eq({true, false})
  end
end
