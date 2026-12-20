# frozen_string_literal: true

module Rubbs
  module Common
    module Line
      class Server
        # One call on a Rubbs::Common::Line::Server, from its session to its end: counted among
        # those on the line (Rubbs::Common::Line::Server::Stopping hangs up on them), its errors
        # logged, +on_session_end+ called and one log line of how it went
        # (#call_facts).
        module Calls
          # @type instance: Server

          private

          def converse(client, address)
            # @type var started: Float
            # @type var ending: ending
            # @type var session: Session?
            started = monotonic
            ending  = :hung_up
            line    = Session.new(timed(client))
            session = line
            enlist(line)
            Log.with_session(line.session_id, caller: line) { line.run }
          rescue IOError, Errno::EPIPE, Errno::ECONNRESET, Errno::ETIMEDOUT
            ending = :dropped
          rescue StandardError => e
            ending = :error
            Rubbs.log('session', e, session: session&.session_id)
          ensure
            finish(client, address, session, ending, started)
          end

          # Counts the call of +session+ among those on the line.
          def enlist(session) = @mu.synchronize { @live[Thread.current] = session }

          # The end of a call: the line closed, the counts and +on_session_end+,
          # and one log line.
          def finish(client, address, session, ending, started)
            @mu.synchronize { @live.delete(Thread.current) }
            client.close rescue nil
            release(address)
            return unless session

            end_session(session)
            facts = call_facts(session, started, @stopping && ending != :error ? :stopped : ending)
            Rubbs.log('call', 'ended', **facts)
            Rubbs.guard(:probe, ip: facts[:ip], seconds: facts[:seconds]) if probe?(session, facts)
          end

          # Whether the call of +session+ (its #call_facts) looks like a port
          # scanner's: straight from the internet over telnet, ended by the
          # caller with no face and no window size, and no program's call
          # (Rubbs::Common::Call::Machine).
          def probe?(session, facts)
            return false unless facts[:via] == 'telnet' && facts[:face] == 'none' && !facts[:naws]
            return false unless %i[hung_up dropped].include?(facts[:end])

            !session.respond_to?(:telnet_env) || session.telnet_env[Call::Machine::VARIABLE].to_s.strip.empty?
          end

          # The facts of the +call ended+ line: the session, the caller's
          # address (+ip+), +seconds+, how it ended (+end+), where it came from
          # (+via+, Rubbs::Common::Line::Session#call_via), the +face+ (+modern+, +petscii+ or
          # +none+), the terminal's +cols+ and +rows+, whether it reported its
          # size (+naws+) and the signed-in caller's name (+user+, not for a
          # guest).
          def call_facts(session, started, ending)
            facts = {
              session: session.session_id,
              ip:      session.caller_ip,
              seconds: (monotonic - started).round,
              end:     ending,
              via:     session.call_via,
              face:    (session.face || :none).to_s,
              cols:    session.term_cols,
              rows:    session.term_rows,
              naws:    session.naws_reported?
            } #: facts
            user = session.caller_name
            facts[:user] = user if user
            facts
          end

          def end_session(session)
            Rubbs.config.on_session_end&.call(session)
          rescue StandardError => e
            Rubbs.log('on_session_end', e, session: session.session_id)
          end
        end
      end
    end
  end
end
