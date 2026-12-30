require "uri"

module Termify::Vision
  class MarkdownView < View
    # :nodoc:
    # Something in the text that a click or a key does something with. It is known by which
    # object it is, so the parts of a link that are on several rows are one.
    abstract class Target
    end

    # :nodoc:
    # A button that copies *block*, which takes up *rows* from the one with the button on.
    class Copy < Target
      # As wide as the longer of what it says, so that nothing moves.
      WIDTH = 10

      getter block : Block
      getter rows : Int32

      def initialize(@block : Block, @rows : Int32)
      end

      def segment : Segment
        Segment.new(" " * WIDTH, target: self)
      end
    end

    # :nodoc:
    class Link < Target
      # What a terminal may be asked to open. Anything else is for the application, such as a
      # file, or could do harm.
      private FOR_TERMINAL = /\A(?:https?|mailto):/i

      # Text that claims to be an address: one that says so, or ends as they mostly do. Not any
      # name with a dot, or files would be taken for hosts.
      private CLAIM = /(?:https?:\/\/|\bwww\.)([^\s\/:?#]+)|\A([\w-]+(?:\.[\w-]+)*\.(?:com|org|net|edu|gov|mil|int|io|co|dev|app|ai|info|biz)(?:\.[a-z]{2})?)(?=[\/:?#]|\z)/i

      getter url : String

      # The *address* may be followed by a title.
      def initialize(address : String)
        @url = (address.split.first? || "").lchop('<').rchop('>')
      end

      def for_terminal : String?
        url if FOR_TERMINAL.matches?(url)
      end

      # Where the link goes, if *text* says that it goes somewhere else.
      def contradicts(text : String) : String?
        return unless match = CLAIM.match(text)

        claimed = plain(match[1]? || match[2])
        host = plain(URI.parse(url).host || "")
        return if host == claimed || host.ends_with?(".#{claimed}")
        host.presence || url
      rescue URI::Error
        url
      end

      private def plain(host : String) : String
        host.downcase.lchop("www.")
      end
    end

    # :nodoc:
    # How a target looks at the moment.
    record TargetState, pointed : Bool = false, focused : Bool = false, copied : Bool = false
  end
end
