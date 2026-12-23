module Termify::Vision
  # :nodoc:
  # The signals a session handles, and the handlers they had before it. Does
  # nothing on Windows, where Crystal has no signals to trap.
  class SignalTraps
    {% if flag?(:windows) %}
      private SIGNALS            = [] of Signal
      private IGNORED_BY_DEFAULT = [] of Signal
    {% else %}
      private SIGNALS            = [Signal::INT, Signal::TERM, Signal::HUP, Signal::TSTP, Signal::CONT, Signal::WINCH]
      private IGNORED_BY_DEFAULT = [Signal::CONT, Signal::WINCH]
    {% end %}

    @previous = [] of {Signal, Proc(Signal, Nil)?}

    def initialize(&@handler : Signal -> Nil)
    end

    # True when something in this process handles SIGINT.
    def self.interrupt_handled? : Bool
      {% if flag?(:windows) %}
        false
      {% else %}
        !Signal::INT.trap_handler?.nil?
      {% end %}
    end

    def trap : Nil
      SIGNALS.each do |signal|
        @previous << {signal, signal.trap_handler?}
        signal.trap(&@handler)
      end
    end

    # Put the previous handlers back. Does nothing when nothing is trapped.
    def release : Nil
      @previous.each { |signal, handler| restore(signal, handler) }
      @previous.clear
    end

    # Crystal ends the process if a signal it has already caught has no handler
    # by the time it is dealt with. A signal that would be ignored anyway gets a
    # handler that does nothing, so a late one is harmless.
    private def restore(signal : Signal, handler : Proc(Signal, Nil)?) : Nil
      if handler
        signal.trap(&handler)
      elsif IGNORED_BY_DEFAULT.includes?(signal)
        signal.trap { }
      else
        signal.reset
      end
    end
  end
end
