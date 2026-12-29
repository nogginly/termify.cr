require "./style_sheet"

module Termify
  module Markdown
    # :nodoc:
    # Is told what an `InlineParser` finds in a text, from left to right.
    module InlineSink
      abstract def text(text : Char | String) : Nil

      # What comes until `#close` for the same element is bold, italic or struck through. They
      # can overlap: one may close while another that was opened after it stays open.
      abstract def open(element : InlineElement) : Nil
      abstract def close(element : InlineElement) : Nil

      abstract def code(text : String) : Nil
      abstract def html(tag : String) : Nil

      # The *text* may have markup of its own, which is for the sink to parse.
      abstract def link(text : String, url : String) : Nil
    end

    # :nodoc:
    # Finds inline markup -- code spans, HTML tags, links, bold, italic and strikethrough -- and
    # tells an `InlineSink`.
    #
    # A single left-to-right pass over the characters, with no tokenizer and no tree. In order of
    # priority:
    #
    #   `code`      -- greedy, no nesting inside
    #   <tag>
    #   [text](url)
    #   **text**    -- bold
    #   ~~text~~    -- strikethrough
    #   *text*      -- italic
    #   _text_      -- italic (mid-word underscores are literals)
    #
    # A mark that is not closed is text.
    class InlineParser
      private INLINE_HTML = /<\/?[a-zA-Z][^>]*>/

      @open = [] of InlineElement

      def initialize(@sink : InlineSink)
      end

      def parse(text : String) : Nil
        @open.clear
        chars = text.chars
        i = 0
        while i < chars.size
          i = case chars[i]
              when '`' then scan_code_span(chars, i)
              when '<' then scan_html_tag(chars, i)
              when '[' then scan_link(chars, i)
              when '*' then scan_star(chars, i)
              when '~' then scan_tilde(chars, i)
              when '_' then scan_underscore(chars, i)
              else          @sink.text(chars[i]); i + 1
              end
        end
      end

      private def open(element : InlineElement) : Nil
        @open << element
        @sink.open(element)
      end

      private def close(element : InlineElement) : Nil
        @open.delete(element)
        @sink.close(element)
      end

      # Each scanner is given the index of its mark, and returns the index to go on from.

      private def scan_code_span(chars : Array(Char), i : Int32) : Int32
        if j = find_char(chars, '`', i + 1)
          @sink.code(chars[i + 1...j].join)
          j + 1
        else
          @sink.text('`')
          i + 1
        end
      end

      # Inline HTML tag.
      private def scan_html_tag(chars : Array(Char), i : Int32) : Int32
        if m = chars[i..].join.match(INLINE_HTML)
          tag = m[0]
          @sink.html(tag)
          i + tag.size
        else
          @sink.text(chars[i])
          i + 1
        end
      end

      # Link span [text](url).
      private def scan_link(chars : Array(Char), i : Int32) : Int32
        if close_bracket = find_char(chars, ']', i + 1)
          if chars[close_bracket + 1]? == '(' &&
             (close_paren = find_char(chars, ')', close_bracket + 2))
            @sink.link(chars[i + 1...close_bracket].join, chars[close_bracket + 2...close_paren].join)
            close_paren + 1
          else
            @sink.text('[')
            i + 1
          end
        else
          @sink.text('[')
          i + 1
        end
      end

      # "*" -- bold (**) or italic (*), determined by whether next char is also "*".
      private def scan_star(chars : Array(Char), i : Int32) : Int32
        if i + 1 < chars.size && chars[i + 1] == '*'
          if @open.includes?(InlineElement::Bold)
            close(InlineElement::Bold)
          elsif find_two_chars(chars, '*', i + 2)
            open(InlineElement::Bold)
          else
            @sink.text("**")
          end
          i + 2
        else
          if @open.includes?(InlineElement::Italic)
            close(InlineElement::Italic)
          elsif find_single_star(chars, i + 1)
            open(InlineElement::Italic)
          else
            @sink.text('*')
          end
          i + 1
        end
      end

      # "~~" -- strikethrough. Lone "~" emitted as literal.
      private def scan_tilde(chars : Array(Char), i : Int32) : Int32
        if i + 1 < chars.size && chars[i + 1] == '~'
          if @open.includes?(InlineElement::Strikethrough)
            close(InlineElement::Strikethrough)
          elsif find_two_chars(chars, '~', i + 2)
            open(InlineElement::Strikethrough)
          else
            @sink.text("~~")
          end
          i + 2
        else
          @sink.text('~')
          i + 1
        end
      end

      # "_" -- italic, with mid-word exemption (snake_case passes through).
      private def scan_underscore(chars : Array(Char), i : Int32) : Int32
        prev_word = i > 0 && chars[i - 1].alphanumeric?
        next_word = i + 1 < chars.size && chars[i + 1].alphanumeric?
        if prev_word && next_word
          @sink.text('_')
        elsif @open.includes?(InlineElement::Italic)
          close(InlineElement::Italic)
        elsif find_closing_underscore(chars, i + 1)
          open(InlineElement::Italic)
        else
          @sink.text('_')
        end
        i + 1
      end

      private def find_char(chars : Array(Char), ch : Char, from : Int32) : Int32?
        i = from
        while i < chars.size
          return i if chars[i] == ch
          i += 1
        end
        nil
      end

      private def find_two_chars(chars : Array(Char), ch : Char, from : Int32) : Int32?
        i = from
        while i + 1 < chars.size
          return i if chars[i] == ch && chars[i + 1] == ch
          i += 1
        end
        nil
      end

      private def find_single_star(chars : Array(Char), from : Int32) : Int32?
        i = from
        while i < chars.size
          if chars[i] == '*'
            if i + 1 < chars.size && chars[i + 1] == '*'
              i += 2
            else
              return i
            end
          else
            i += 1
          end
        end
        nil
      end

      private def find_closing_underscore(chars : Array(Char), from : Int32) : Int32?
        i = from
        n = chars.size
        while i < n
          if chars[i] == '_'
            prev_word = i > 0 && chars[i - 1].alphanumeric?
            next_word = i + 1 < n && chars[i + 1].alphanumeric?
            return i unless prev_word && next_word
          end
          i += 1
        end
        nil
      end
    end
  end
end
