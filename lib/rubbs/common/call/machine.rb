# frozen_string_literal: true

module Rubbs
  module Common
    module Call
      # Calls from programs instead of people: a game that keeps its scores on
      # the board, say. Such a client names its protocol at once with telnet
      # NEW-ENVIRON (the USERVAR VARIABLE, sent unasked with INFO); when the
      # board has a handler for that name (Rubbs::Common::Board::BoardDefinition#machine)
      # the call skips the terminal question, the splash and the faces and runs
      # the handler, which talks to the line with
      # Rubbs::Common::Line::Telnet::LineInput#machine_line and
      # Rubbs::Common::Line::Telnet#write_raw. Any other call goes on to the
      # people's flow as before.
      #
      # A client sends, before anything else:
      #
      #   IAC SB NEW-ENVIRON INFO USERVAR "RUBBS_MACHINE" VALUE "WJ1" IAC SE
      module Machine
        # The NEW-ENVIRON variable that names the protocol.
        VARIABLE = 'RUBBS_MACHINE'
        # Seconds to wait for the telnet negotiation (and the protocol's name).
        SETTLE = 1.5

        # The flow of a board with machine handlers: the handler of the call's
        # protocol, or +people+ (a Rubbs::Common::Call::Flow).
        #
        # [handlers] a Hash of protocol name => a block given the session and
        #            the domain object
        # [board]    the domain object
        # [people]   the flow of every other call
        #
        # Returns a Rubbs::Common::Call::Flow that halts after a handler.
        #
        # Rubbs.board builds it; a board does not call it.
        def self.flow(handlers, board, people)
          Flow.define do
            call do
              handler = handlers[Machine.protocol(session)]
              if handler
                handler.call(session, board)
                next :halt
              end

              FlowRunner.new(session, context[:session_id], people, context: context).run
              nil
            end
          end
        end

        # The protocol the line named (the VARIABLE it sent within SETTLE
        # seconds), or +nil+. Waits for the negotiation the way
        # Rubbs::Common::Call::Terminal.guess does, so a person's call loses no time.
        def self.protocol(session)
          return nil unless session.respond_to?(:telnet_env)

          session.settle(timeout: SETTLE, env: VARIABLE)
          name = session.telnet_env[VARIABLE].to_s.strip
          name.empty? ? nil : name
        end
      end
    end
  end
end
