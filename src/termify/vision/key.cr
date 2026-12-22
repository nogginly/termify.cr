module Termify::Vision
  # A key press: a character or a named key, and the modifiers held with it.
  #
  # - Typing `A` is the character `A` with no modifier. With Alt or Ctrl, a
  #   letter is lowercase and Shift is a modifier: Alt-Shift-A is `a`.
  # - Without the CSI u protocol some keys share a byte and cannot be told
  #   apart. Ctrl-I is reported as `Tab` and Ctrl-M as `Enter`.
  # - Characters arrive one code point at a time, so an emoji made of several
  #   is several presses.
  struct Key
    # Keys that are not characters.
    enum Name
      Escape
      Enter
      Tab
      Backspace
      Insert
      Delete
      Home
      End
      PageUp
      PageDown
      Up
      Down
      Left
      Right
      F1
      F2
      F3
      F4
      F5
      F6
      F7
      F8
      F9
      F10
      F11
      F12
    end

    getter code : Char | Name
    getter modifiers : Modifiers

    def initialize(@code : Char | Name, @modifiers : Modifiers = Modifiers::None)
    end

    # True for *char* pressed with exactly *modifiers*: `key.char?('q')`,
    # `key.char?('c', :ctrl)`.
    def char?(char : Char, modifiers : Modifiers = Modifiers::None) : Bool
      code == char && self.modifiers == modifiers
    end

    # True for the key *name* pressed with exactly *modifiers*:
    # `key.name?(:escape)`, `key.name?(:left, :ctrl)`.
    def name?(name : Name, modifiers : Modifiers = Modifiers::None) : Bool
      code == name && self.modifiers == modifiers
    end
  end
end
