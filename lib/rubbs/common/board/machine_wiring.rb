# frozen_string_literal: true

module Rubbs
  module Common
    module Board
      # How a Rubbs::Common::Board::BoardDefinition takes the calls of programs
      # (Rubbs::Common::Call::Machine) beside the people's, and its root flow.
      module MachineWiring
        # A handler for the programs that call with the protocol +name+
        # (Rubbs::Common::Call::Machine): the block is given the session and the
        # domain object, and the call ends when it returns.
        #
        #   machine('WJ1') { |session, board| WarpJunctionLine.new(session, board).run }
        def machine(name, &handler)
          raise ArgumentError, 'machine needs a block' unless handler

          machines[name.to_s] = handler
        end

        # The root flow: a program's call to its #machine handler, else the
        # terminal question with two faces, the one face's flow with one.
        def flow
          people = people_flow
          return people if machines.empty?

          Call::Machine.flow(machines, @board, people)
        end

        private

        def machines = @machines ||= {}

        def people_flow
          faces = @faces.to_h { |name, face| [name, face_flow(face, @goodbye && !@own_goodbye.include?(name))] }
          return Call::Terminal.only(*faces.first) if faces.size == 1

          Call::Terminal.flow(title: @title, modern: faces.fetch(:modern), petscii: faces.fetch(:petscii), splash: @preset.splash)
        end
      end
    end
  end
end
