module Termify::Vision
  # Remembers the last answer to a question that is slow to work out, and what it was
  # asked about. A view uses one for `View#height_for`, which is asked before every frame:
  #
  # ```
  # @rows = Termify::Vision::Memo({String, Int32}, Array(String)).new
  #
  # def height_for(width : Int32) : Int32?
  #   @rows.get({text, width}) { Termify::Vision::Wrap.rows(text, width) }.size
  # end
  # ```
  #
  # Put everything the answer depends on in the key. It then needs no resetting when one
  # of them changes.
  class Memo(K, V)
    @last : {K, V}? = nil

    # The answer for *key*: the last one if it was for an equal key, or else what the block
    # returns.
    def get(key : K, & : -> V) : V
      if last = @last
        return last[1] if last[0] == key
      end
      answer = yield
      @last = {key, answer}
      answer
    end
  end
end
