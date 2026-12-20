require "./ansi"
require "./terminal"
require "./vision/*"

module Termify
  # A layer for full-screen terminal applications: cells painted into a surface,
  # emitted as the difference from the previous frame. Opt in with
  # `require "termify/vision"`; nothing else in Termify depends on it.
  module Vision
  end
end
