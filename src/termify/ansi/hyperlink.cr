module Termify::ANSI
  # Text that the terminal opens as a link, through OSC 8. How the user opens it is up to the
  # terminal: most want Cmd or Ctrl held for a click. One that does not have this ignores it, and
  # shows the text as usual.
  module Hyperlink
    CLOSE = "\e]8;;\e\\"

    # What is written from here on, up to `CLOSE` or another link, opens *url*. Parts of a link
    # that are written apart, as on two rows, belong together if they have the same *url*.
    def self.open(url : String) : String
      "\e]8;id=#{id(url)};#{encoded(url)}\e\\"
    end

    # Only these characters may be in the sequence. Any other could end it, and what follows
    # would be taken for commands.
    private def self.encoded(url : String) : String
      String.build do |io|
        url.each_byte { |byte| 33 <= byte <= 126 ? io.write_byte(byte) : io << '%' << byte.to_s(16, upcase: true, precision: 2) }
      end
    end

    private def self.id(url : String) : String
      url.each_byte.reduce(5381_u32) { |hash, byte| (hash &* 33) ^ byte }.to_s(36)
    end
  end
end
