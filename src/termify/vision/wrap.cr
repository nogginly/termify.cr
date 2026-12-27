module Termify::Vision
  # Breaks text into rows that fit a number of columns.
  module Wrap
    # The rows of *text*, each at most *width* columns wide. Every line of the text
    # starts a new row, and an empty one is an empty row.
    #
    # A row ends after a space where it can, and the spaces there are dropped. It can
    # also end on either side of a wide character, since Chinese and Japanese are
    # written without spaces. A word that is longer than a row is broken where the row is
    # full. Spaces at the start of a line are kept.
    def self.rows(text : String, width : Int32) : Array(String)
      rows = [] of String
      text.each_line do |line|
        plain?(line) ? wrap_plain(line, width, rows) : wrap_clusters(line, width, rows)
      end
      rows
    end

    # Where each of the rows of *text* starts, counted in `Char`s, for a view in which there
    # is a place for every character. So unlike `.rows` there is one for no text, and one
    # after a line break at the end. The spaces that `.rows` drops belong to the row they
    # end.
    def self.starts(text : String, width : Int32) : Array(Int32)
      starts = [] of Int32
      offset = 0
      text.split('\n') do |line|
        each_start(line, width) { |start| starts << offset + start }
        offset += line.size + 1
      end
      starts
    end

    private def self.each_start(line : String, width : Int32, & : Int32 ->) : Nil
      if plain?(line)
        each_row(line.bytesize, width, about_plain(line)) { |first, _| yield first }
      else
        clusters = clusters_of(line)
        offsets = clusters.accumulate(0) { |offset, cluster| offset + cluster.size }
        each_row(clusters.size, width, about_clusters(clusters)) { |first, _| yield offsets[first] }
      end
    end

    # True when every byte is a character of one column. Most text is, and it need not
    # be split into clusters, which is by far the slowest part.
    private def self.plain?(line : String) : Bool
      line.each_byte.all? { |byte| 0x20 <= byte < 0x7F }
    end

    private def self.wrap_plain(line : String, width : Int32, rows : Array(String)) : Nil
      each_row(line.bytesize, width, about_plain(line)) do |first, past|
        rows << line.byte_slice(first, past - first).rstrip(' ')
      end
    end

    private def self.wrap_clusters(line : String, width : Int32, rows : Array(String)) : Nil
      clusters = clusters_of(line)
      each_row(clusters.size, width, about_clusters(clusters)) do |first, past|
        rows << clusters[first...past].join.rstrip(' ')
      end
    end

    private def self.clusters_of(line : String) : Array(String)
      clusters = [] of String
      line.each_grapheme { |grapheme| clusters << grapheme.to_s }
      clusters
    end

    private def self.about_plain(line : String) : Int32 -> {Bool, Int32}
      ->(index : Int32) { {line.byte_at(index) === ' ', 1} }
    end

    private def self.about_clusters(clusters : Array(String)) : Int32 -> {Bool, Int32}
      widths = clusters.map { |cluster| Glyph.width_of(cluster) }
      ->(index : Int32) { {clusters[index] == " ", widths[index]} }
    end

    # Yield where each row starts and ends, in a line of *size* characters. *about* says
    # of each whether it is a space, and its width.
    #
    # Spaces never overflow a row, as those at its end are dropped. `cut` is the last place
    # seen on this row where it may end.
    private def self.each_row(size : Int32, width : Int32, about : Int32 -> {Bool, Int32}, & : Int32, Int32 ->) : Nil
      start = index = column = 0
      cut = nil
      words = false
      while index < size
        space, columns = about.call(index)
        wide = columns == 2
        cut = index if wide && words
        if !space && column + columns > width && index > start
          index = cut || index
          yield start, index
          start = index
          column = 0
          cut = nil
          words = false
          next
        end
        words ||= !space
        column += columns
        index += 1
        cut = index if words && (space || wide)
      end
      yield start, size
    end
  end
end
