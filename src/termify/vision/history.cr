require "json"

module Termify::Vision
  # The texts sent from a prompt, to go back to with Up and Down.
  #
  # ```
  # history = Termify::Vision::History.new
  # history.load(path)
  # prompt.history = history
  # prompt.on_submit do |text|
  #   history.add(text)
  #   history.save(path)
  #   prompt.text = ""
  # end
  # ```
  #
  # Changing an old entry leaves it as it was sent. The change is kept only until the next
  # `#add`, and so is the text that was being typed when browsing began.
  #
  # It remembers where the browsing has got to, so give each prompt one of its own.
  class History
    # What was sent, oldest first, and each text once.
    getter entries = [] of String

    # The most entries to keep.
    getter limit : Int32

    # Which entry is showing. One past the last is the text being typed.
    @index = 0

    # What the entries were changed to while browsing, and the text being typed.
    @changed = {} of Int32 => String

    def initialize(@limit : Int32 = 1000)
    end

    # Add *text* as the last entry, unless it is blank, and end the browsing. If it is there
    # already it moves to the end.
    def add(text : String) : Nil
      unless text.blank?
        entries.delete(text)
        entries << text
      end
      settle
    end

    # The entry before the one showing, or nil at the first. *current* is the text as it is
    # now, to come back to.
    def back(current : String) : String?
      go_to(@index - 1, current)
    end

    # The entry after the one showing, or the text that was being typed. Nil when that is what
    # shows.
    def forward(current : String) : String?
      go_to(@index + 1, current)
    end

    # The entry at *index* in `#entries`, from where browsing then goes on. One past the last
    # is the text that was being typed, and beyond that is nil.
    def go_to(index : Int32, current : String) : String?
      return unless index.in?(0..entries.size)
      @changed[@index] = current
      @index = index
      @changed[index]? || entries[index]? || ""
    end

    # Which entries contain *text*, in upper or lower case, newest first. For no text, all.
    def search(text : String) : Array(Int32)
      wanted = text.downcase
      found = (0...entries.size).select { |index| entries[index].downcase.includes?(wanted) }
      found.reverse!
    end

    # Read the entries from a file that `#save` wrote, in place of those there are. A file that
    # does not exist has none.
    def load(path : Path | String) : Nil
      File.open(path) { |file| load(file) }
    rescue File::NotFoundError
      entries.clear
      settle
    end

    # Likewise from *io*. Lines that `#save` cannot have written are left out.
    def load(io : IO) : Nil
      texts = io.each_line.compact_map { |line| parse(line) }.to_a
      @entries = texts.reverse!.uniq!.reverse!
      settle
    end

    # Write the entries to a file, which only the user can read if it is new. A prompt may have
    # been given things that are nobody else's business.
    def save(path : Path | String) : Nil
      File.open(path, "w", perm: 0o600) { |file| save(file) }
    end

    # Likewise to *io*: each on a line of its own, as a JSON string.
    def save(io : IO) : Nil
      entries.each { |entry| io.puts(entry.to_json) }
    end

    # Forget the browsing, and what is over the limit.
    private def settle : Nil
      entries.shift(Math.max(entries.size - limit, 0))
      @changed.clear
      @index = entries.size
    end

    private def parse(line : String) : String?
      text = String.from_json(line.scrub)
      text unless text.blank?
    rescue JSON::ParseException
    end
  end
end
