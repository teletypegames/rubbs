# frozen_string_literal: true

module Rubbs
  module Common
    module Line
      class Gateway
        # The XMODEM download of the other board that a crossing carries
        # (Rubbs::Common::Files::Xmodem), as far as the caller's line needs to
        # know it: whether the caller's terminal is no telnet client and takes
        # the bytes plain, a data 255 not doubled.
        #
        # The download begins with the other board's offer of telnet BINARY mode;
        # the byte the terminal starts it with then tells, by the rule of
        # Xmodem.plain_start?.
        class Download
          include Telnet::Codes

          # Creates it for one crossing. +telnet+ tells whether the caller's
          # terminal has sent a telnet command before
          # (Rubbs::Common::Line::Telnet#telnet_client?).
          def initialize(telnet:)
            @telnet  = telnet
            @running = false
            @waiting = false
            @plain   = false
          end

          # The caller's terminal sent a telnet command: it is a telnet client.
          def telnet! = @telnet = true

          # The other board turned BINARY mode on or off by the telnet
          # +command+: on, a download is about to start; off, it is over.
          def switch(command)
            @running = [WILL, DO].include?(command)
            return unless @running

            @waiting = true
            @plain   = false
          end

          # Whether the caller is told the last #switch: a terminal that took
          # the file plain is not told the end, it would read it as text.
          def announced? = @running || !@plain

          # Looks for the byte that starts the download in the +data+ (a String)
          # of the caller.
          def heard(data)
            return unless @waiting

            start = data.each_byte.find { |byte| [Files::Xmodem::CRC_START, Files::Xmodem::NAK].include?(byte) } or return
            @plain   = Files::Xmodem.plain_start?(start, telnet: @telnet)
            @waiting = false
          end

          # Whether the other board's data goes to the caller plain now.
          def plain? = @running && @plain
        end
      end
    end
  end
end
