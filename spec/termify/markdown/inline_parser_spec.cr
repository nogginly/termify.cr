require "../../spec_helper"

# Writes down what it is told, as if it were HTML.
private class Recorder
  include Termify::Markdown::InlineSink

  getter found = ""

  def text(text : Char | String) : Nil
    @found += text.to_s
  end

  def open(element : Termify::Markdown::InlineElement) : Nil
    @found += "<#{element}>"
  end

  def close(element : Termify::Markdown::InlineElement) : Nil
    @found += "</#{element}>"
  end

  def code(text : String) : Nil
    @found += "<code #{text}>"
  end

  def html(tag : String) : Nil
    @found += "<html #{tag}>"
  end

  def link(text : String, url : String) : Nil
    @found += "<link #{text} to #{url}>"
  end
end

private def found(text : String) : String
  recorder = Recorder.new
  Termify::Markdown::InlineParser.new(recorder).parse(text)
  recorder.found
end

Spectator.describe Termify::Markdown::InlineParser do
  it "finds each kind of markup" do
    expect(found("a **b** ~~c~~ *d* _e_")).to eq("a <Bold>b</Bold> <Strikethrough>c</Strikethrough> <Italic>d</Italic> <Italic>e</Italic>")
    expect(found("`x*y*` <br> [a *b*](http://c)")).to eq("<code x*y*> <html <br>> <link a *b* to http://c>")
  end

  it "takes a mark that is not closed for text" do
    expect(found("**a `b [c](d ~~ 2 * 3")).to eq("**a `b [c](d ~~ 2 * 3")
    expect(found("snake_case_name")).to eq("snake_case_name")
  end

  it "reports spans that overlap as they come" do
    expect(found("**a *b** c*")).to eq("<Bold>a <Italic>b</Bold> c</Italic>")
  end
end
