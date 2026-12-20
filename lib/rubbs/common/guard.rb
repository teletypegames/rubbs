# frozen_string_literal: true

require 'time'

module Rubbs
  module Common
    # The lines a firewall bans by: a caller from the internet who did
    # something only an attacker or a scanner does. Each is a +guard+ line
    # of Rubbs.log (level +warn+) and, when <tt>Rubbs.config.guard_log</tt>
    # names a file (the +BBS_GUARD_LOG+ environment variable), one line
    # appended to that file too, in a fixed form a fail2ban filter can read
    # whatever the log format is:
    #
    #   2026-12-15T22:41:07+01:00 ttg-gate-bbs guard login_failed ip=203.0.113.9 name=root
    #
    # The events Rubbs writes:
    #
    # [+login_failed+] a wrong password (Rubbs::Common::Auth::Directory#log_in)
    # [+locked+]       a password tried for a name or a line that is locked out
    # [+probe+]        a telnet call that ended without a face and without
    #                  telling its window size (NAWS), as port scanners and
    #                  password-guessing bots do; a program's call
    #                  (Rubbs::Common::Call::Machine) is not one
    # [+crowded+]      a call turned away because its address already had
    #                  <tt>Rubbs.config.max_sessions_per_ip</tt> calls on
    #
    # Only a public address (Rubbs::Common::Line::Address.public?) gets a
    # line: a neighbour on the Docker network, a proxy and a test's pipe never
    # do. The file is opened for each line and written in one call, so the
    # processes of two deploys (blue and green) can share it.
    #
    # A fail2ban filter for it:
    #
    #   [Definition]
    #   failregex = ^\s*\S+ guard (?:login_failed|locked|probe|crowded) ip=<HOST>(?: |$)
    module Guard
      # The events Guard.report takes.
      EVENTS = %i[login_failed locked probe crowded].freeze #: Array[event]
      # The longest value of a fact in a line of the file, in characters.
      FACT_LENGTH = 40

      @mutex = Mutex.new

      class << self
        # Reports +event+ (one of EVENTS) of the caller at +ip+ (a String or
        # an IPAddr) with +facts+, more keys and values (a name tried, the
        # seconds of a call). Does nothing for an address that is not public.
        # Raises ArgumentError for an unknown event. Returns +nil+.
        def report(event, ip:, **facts)
          raise ArgumentError, "unknown guard event #{event.inspect}" unless EVENTS.include?(event)
          return nil unless Line::Address.public?(ip)

          Rubbs.log('guard', event.to_s, level: :warn, event: event.to_s, ip: ip.to_s, **facts)
          append(line(event, ip, facts))
          nil
        end

        # The line of the guard file for +event+ of +ip+ with +facts+,
        # without its line end: each fact as <tt>key=value</tt>, the value
        # without spaces and cut at FACT_LENGTH characters.
        def line(event, ip, facts)
          words = facts.map { |key, value| " #{key}=#{fact(value)}" }.join
          "#{Time.now.iso8601} #{Rubbs.config.log_tag} guard #{event} ip=#{ip}#{words}"
        end

        private

        def fact(value) = value.to_s.gsub(/[[:space:]]+/, '_')[0, FACT_LENGTH] #: String

        def append(text)
          path = Rubbs.config.guard_log.to_s
          return if path.empty?

          @mutex.synchronize { File.open(path, 'a') { |file| file.write("#{text}\n") } }
        rescue SystemCallError, IOError => e
          Rubbs.log('guard log', e, level: :warn, path: path)
        end
      end
    end
  end
end
