require "tartrazine"
require "./line"

module Termify::Vision
  class MarkdownView < View
    # :nodoc:
    # Finds the comments, strings and so on in source code.
    module Highlighter
      Theme.register("markdown-code-comment", Look.new(dim: true))
      Theme.register("markdown-code-string", Look.new(fg: :green))
      Theme.register("markdown-code-number", Look.new(fg: :yellow))
      Theme.register("markdown-code-keyword", Look.new(fg: :magenta))
      Theme.register("markdown-code-name", Look.new(fg: :cyan))
      Theme.register("markdown-code-inserted", Look.new(fg: :green))
      Theme.register("markdown-code-deleted", Look.new(fg: :red))
      Theme.register("markdown-code-heading", Look.new(bold: true))

      # How the types of tartrazine's tokens begin, and the section for each. The first that
      # fits is taken. Names that are not here are variables and the like, and stay plain.
      private SECTIONS = {
        "Comment"           => "markdown-code-comment",
        "LiteralString"     => "markdown-code-string",
        "Literal"           => "markdown-code-number",
        "KeywordConstant"   => "markdown-code-number",
        "Keyword"           => "markdown-code-keyword",
        "NameKeyword"       => "markdown-code-keyword",
        "NameAttribute"     => "markdown-code-name",
        "NameBuiltin"       => "markdown-code-name",
        "NameClass"         => "markdown-code-name",
        "NameConstant"      => "markdown-code-name",
        "NameDecorator"     => "markdown-code-name",
        "NameFunction"      => "markdown-code-name",
        "NameNamespace"     => "markdown-code-name",
        "NameTag"           => "markdown-code-name",
        "GenericInserted"   => "markdown-code-inserted",
        "GenericDeleted"    => "markdown-code-deleted",
        "GenericHeading"    => "markdown-code-heading",
        "GenericSubheading" => "markdown-code-heading",
      }

      # The first word after a fence, without options such as `{1,3}`.
      private LANGUAGE = /\A[\w+#.-]+/

      @@looks = {} of String => Array(String)

      # Each of *lines* in segments. All are looked at together, since a comment or a string
      # can go on over several. In a language that is not known, they are plain.
      def self.highlight(lines : Array(String), language : String) : Array(Array(Segment))
        plain = lines.map { |line| [Segment.new(line)] }
        return plain unless name = language[LANGUAGE]?

        found = split(Tartrazine.lexer(name: name).tokenizer(lines.join('\n'))).first(lines.size)
        same?(found, lines) ? found : plain
      rescue
        # Tartrazine does not know the language, or its lexer has failed on this code.
        plain || [] of Array(Segment)
      end

      private def self.split(tokens) : Array(Array(Segment))
        found = [[] of Segment]
        tokens.each do |token|
          token[:value].split('\n').each_with_index do |text, index|
            found << [] of Segment if index > 0
            found.last << Segment.new(text, looks(token[:type])) unless text.empty?
          end
        end
        found
      end

      # Whether a lexer has kept to the text. It is shown as it is whatever the lexer does.
      private def self.same?(found : Array(Array(Segment)), lines : Array(String)) : Bool
        found.size == lines.size && found.zip(lines).all? { |segments, line| segments.join(&.text) == line }
      end

      private def self.looks(type : String) : Array(String)
        @@looks[type] ||= SECTIONS.compact_map { |start, section| section if type.starts_with?(start) }.first(1)
      end
    end
  end
end
