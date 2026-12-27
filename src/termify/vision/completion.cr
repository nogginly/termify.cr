module Termify::Vision
  # Finds what the text before the cursor could go on with. It asks several sources in turn,
  # and the first with an answer is used. Give it to a `TextArea` or a `TextField`:
  #
  # ```
  # completion = Termify::Vision::Completion.new
  # completion.source(as_typed: true) do |before|
  #   next unless before.starts_with?('/') && !before.includes?(' ')
  #   found = commands.select(&.name.starts_with?(before))
  #   entries = found.map { |command| Termify::Vision::Completion::Entry.new(command.name, about: command.help) }
  #   Termify::Vision::Completion::Offer.new(before.size, entries)
  # end
  # completion.source(&Termify::Vision::Completion.files)
  # prompt.completion = completion
  # ```
  #
  # The key for `Editing::Complete`, Tab, opens the list. It also inserts what all the entries
  # begin with, and when that adds nothing to a list that is open, it takes the selected one.
  # Up and Down select, Enter and a click take, and Escape closes the list. Typing narrows it.
  # Enter submits instead when the selected entry is already there in full.
  class Completion
    # Something to put in. *label* is shown for it in the list, and *about* beside the list
    # while it is selected. *more* is for one that leads to others, such as a folder: once it is
    # taken, the source is asked again.
    struct Entry
      getter text : String
      getter label : String
      getter about : String?
      getter? more : Bool

      def initialize(@text : String, *, label : String? = nil, @about : String? = nil, @more : Bool = false)
        @label = label || text
      end
    end

    # What a source has to offer: how many `Char`s before the cursor an entry replaces, and the
    # entries, best first.
    record Offer, replaces : Int32, entries : Array(Entry)

    # A block that is given the text before the cursor. It returns nil when that is not its
    # business.
    alias Source = Proc(String, Offer?)

    # A path at the end of the text: up to the last slash, and the name after it.
    private PATH = /(?<!\S)((?:\.{1,2}|~)?\/(?:\S*\/)?)([^\s\/]*)\z/

    # Every source, with whether it is asked as the user types.
    @sources = [] of {Source, Bool}

    # Add a source, to be asked after those there are. With *as_typed* its list opens as the user
    # types, and otherwise only on Tab.
    #
    # The block is called on each key while its list is open, so it must be fast.
    def source(*, as_typed : Bool = false, &block : String -> Offer?) : Nil
      @sources << {block, as_typed}
    end

    # The first offer with any entries for the text *before* the cursor, and the source it is
    # from. When the user is only *typing*, just those sources are asked that want to be, and
    # *current*, whose list is open.
    protected def ask(before : String, typing : Bool, current : Source?) : {Offer, Source}?
      @sources.each do |source, as_typed|
        next if typing && !as_typed && source != current
        offer = source.call(before)
        return {offer, source} if offer && !offer.entries.empty?
      end
    end

    # A source for files and folders, for a path that begins with `./`, `../`, `~/` or `/`.
    # *folder* is where relative ones start. Names that begin with a dot are offered once the dot
    # is typed. A path ends at a space, so one that contains a space cannot be gone into.
    def self.files(folder : Path | String = ".") : Source
      base = Path[folder]
      Source.new { |before| PATH.match(before).try { |match| files_in(base, match[1], match[2]) } }
    end

    private def self.files_in(base : Path, typed : String, name : String) : Offer?
      folder = Path[typed].expand(base, home: true)
      names = Dir.children(folder).select! do |child|
        child.starts_with?(name) && (name.starts_with?('.') || !child.starts_with?('.'))
      end
      entries = names.sort_by!(&.downcase).map do |child|
        more = File.directory?(folder / child)
        child += "/" if more
        Entry.new("#{typed}#{child}", label: child, more: more)
      end
      Offer.new(typed.size + name.size, entries)
    rescue File::Error
    end
  end
end
