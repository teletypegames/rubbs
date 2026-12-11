# frozen_string_literal: true

require 'test_helper'

class MachineTest < Minitest::Test
  E = Rubbs::Common::Line::Telnet::Environ
  M = Rubbs::Common::Call::Machine

  def setup = @session = FakeSession.new

  def teardown = @session.fake_line.close

  def test_a_program_names_its_protocol_without_waiting_out_the_settle
    @session.fake_line.caller.write(E.info(M::VARIABLE => 'WJ1'))
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    assert_equal 'WJ1', M.protocol(@session)
    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 1.0
  end

  def test_a_person_has_no_protocol
    @session.fake_line.caller.write([255, 250, 31, 0, 80, 0, 24, 255, 240].pack('C*'))
    assert_nil M.protocol(@session)
  end

  def test_a_settle_that_ran_out_is_not_waited_again
    @session.settle(timeout: 0.1)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    @session.settle(timeout: 1)
    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 0.5
  end

  def test_machine_line_reads_without_echo_and_skips_telnet
    @session.fake_line.caller.write("#{[255, 251, 1].pack('C*')}WJ1 HELLO\r\n\r\nNEXT\n")
    assert_equal 'WJ1 HELLO', @session.machine_line(timeout: 1)
    assert_equal 'NEXT', @session.machine_line(timeout: 1)
    assert_equal :timeout, @session.machine_line(timeout: 0.1)
  end

  def test_machine_line_cuts_a_long_line
    @session.fake_line.caller.write("#{'x' * 20}\r")
    assert_equal 'x' * 8, @session.machine_line(timeout: 1, max: 8)
  end

  def test_the_board_runs_the_handler_of_the_protocol
    ran = nil
    definition = Rubbs::Common::Board::BoardDefinition.new('Sample BBS') do
      machine('WJ1') { |session, _board| ran = session }
      petscii(Rubbs::Common::Call::Flow.define { call { :halt } })
    end
    @session.fake_line.caller.write(E.info(M::VARIABLE => 'WJ1'))
    Rubbs::Common::Call::FlowRunner.new(@session, 1, definition.flow).run
    assert_same @session, ran
  end
end
