require "./line"

module Termify::Vision
  class MarkdownView < View
    # :nodoc:
    # Turns inline markup into segments.
    class Inline
      include Markdown::InlineSink

      Theme.register("markdown-strong", Look.new(bold: true))
      Theme.register("markdown-emphasis", Look.new(italic: true))
      Theme.register("markdown-strikethrough", Look.new(strikethrough: true))
      Theme.register("markdown-code-span", Look.new(fg: :cyan))
      Theme.register("markdown-link", Look.new(underline: true), pointed: Look.new(bold: true),
        focused: Look.new(reverse: true))
      Theme.register("markdown-link-address", Look.new(bold: true))
      Theme.register("markdown-html", Look.new(dim: true))

      private LOOKS = {
        Markdown::InlineElement::Bold          => "markdown-strong",
        Markdown::InlineElement::Italic        => "markdown-emphasis",
        Markdown::InlineElement::Strikethrough => "markdown-strikethrough",
      }

      getter segments = [] of Segment

      @text = String::Builder.new

      # Those of what the text is in, and of the spans that are open.
      @looks : Array(String)

      def initialize(looks : Array(String))
        @looks = looks.dup
      end

      def self.segments(text : String, looks : Array(String) = [] of String) : Array(Segment)
        inline = new(looks)
        Markdown::InlineParser.new(inline).parse(text)
        inline.flush
        inline.segments
      end

      def text(text : Char | String) : Nil
        @text << text
      end

      def open(element : Markdown::InlineElement) : Nil
        flush
        @looks << LOOKS[element]
      end

      def close(element : Markdown::InlineElement) : Nil
        flush
        @looks.delete(LOOKS[element])
      end

      def code(text : String) : Nil
        flush
        segments << Segment.new(text, @looks + ["markdown-code-span"])
      end

      def html(tag : String) : Nil
        flush
        segments << Segment.new(tag, @looks + ["markdown-html"])
      end

      def link(text : String, url : String) : Nil
        flush
        link = Link.new(url)
        parts = Inline.segments(text, @looks).map(&.copy_with(target: link))
        segments.concat(parts)
        link.contradicts(parts.join(&.text)).try do |address|
          segments << Segment.new(" (#{address})", @looks + ["markdown-link-address"])
        end
      end

      protected def flush : Nil
        text = @text.to_s
        @text = String::Builder.new
        segments << Segment.new(text, @looks.dup) unless text.empty?
      end
    end
  end
end
