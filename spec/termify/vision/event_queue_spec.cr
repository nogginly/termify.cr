require "../../spec_helper"
require "../../../src/termify/vision"

private alias EventQueue = Termify::Vision::EventQueue
private alias Key = Termify::Vision::Key

Spectator.describe Termify::Vision::EventQueue do
  it "returns events in order, then nil" do
    queue = EventQueue.new
    queue.push(Key.new('a'))
    queue.push(Key.new('b'))
    expect([queue.shift?, queue.shift?, queue.shift?]).to eq([Key.new('a'), Key.new('b'), nil])
  end

  it "returns the events left when finished before raising" do
    queue = EventQueue.new
    queue.push(Key.new('a'))
    queue.finish
    expect(queue.shift?).to eq(Key.new('a'))
    expect { queue.shift? }.to raise_error(IO::EOFError)
  end

  it "gathers notices until they are taken" do
    queue = EventQueue.new
    queue.notify(:redraw)
    queue.notify(:suspend)
    queue.notify(:redraw)
    expect({queue.take_notices, queue.take_notices})
      .to eq({EventQueue::Notice::Redraw | EventQueue::Notice::Suspend, EventQueue::Notice::None})
  end

  it "wakes for something queued before or during the wait" do
    queue = EventQueue.new
    queue.push(Key.new('a'))
    before = queue.wait(5.seconds)
    spawn { queue.finish }
    expect({before, queue.wait(5.seconds)}).to eq({true, true})
  end

  it "can be interrupted, before or during the wait, without losing an event" do
    queue = EventQueue.new
    queue.interrupt
    queue.push(Key.new('a'))
    before = queue.wait(nil)
    spawn { queue.interrupt }
    expect({before, queue.shift?, queue.wait(nil)}).to eq({false, Key.new('a'), false})
  end

  it "says when the time ran out" do
    expect(EventQueue.new.wait(1.millisecond)).to be_false
  end
end
