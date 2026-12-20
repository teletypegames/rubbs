# frozen_string_literal: true

module Rubbs
  module Common
    module Board
      # The board's domain object, declared: its settings from the environment,
      # its files, its services and its background work. A board's class
      # includes it and says what it has; Rubbs.board makes one at boot and calls
      # #start.
      #
      #   class FeediaBBS
      #     include Rubbs::Common::Board::Domain
      #
      #     setting :refresh, 3600                       # FEEDIA_BBS_REFRESH, an Integer
      #     path     :db, 'data/feedia.sqlite3'          # FEEDIA_BBS_DB, against the board's root
      #     database :db, MIGRATIONS                     # opened at start, Rubbs::Common::Storage::Model classes bound
      #
      #     service(:feeds) { FeedService.new }
      #     service(:inbox) { InboxService.new(feeds) }
      #
      #     background('catalog refresh', every: -> { refresh }) { feeds.refresh }
      #   end
      #
      # A service is made on first use, in the order the board uses them, so one
      # can use another. #services hands them all to the faces by name.
      module Domain
        # Adds the class macros (ClassMethods) to +base+.
        def self.included(base)
          base.extend(ClassMethods)
        end

        # The declarations of a domain class.
        module ClassMethods
          # The board's root folder, where #path resolves relative files: the
          # current directory, where +bbs.rb+ runs, unless set.
          attr_writer :root

          # The board's root folder (see #root=).
          def root = @root || Dir.pwd

          # The prefix of the board's environment variables: Rubbs::Common::Board::Config#env_prefix
          # (set by Rubbs.board), else the one declared with <tt>env_prefix
          # 'FEEDIA_BBS_'</tt>, else the class name's (+FeediaBBS+ →
          # +FEEDIA_BBS_+), so a tool or a test can make the domain object without
          # Rubbs.board.
          def env_prefix(value = nil)
            return @env_prefix = value if value

            Rubbs.config.env_prefix || @env_prefix || "#{name.gsub(/([A-Z]+)([A-Z][a-z])/, '\\1_\\2')
                                                          .gsub(/([a-z\d])([A-Z])/, '\\1_\\2').upcase}_"
          end

          # The declared services, settings and background jobs, in order.
          def declared = @declared ||= { services: [], settings: {}, variables: {}, jobs: [], databases: {} }

          # The environment variables the settings read, full names with
          # #env_prefix: what a board's +env-example+ lists.
          def environment_variables = declared[:variables].values.map { |variable| "#{env_prefix}#{variable}" }

          # Declares the setting +name+: an instance method that reads
          # <tt><env_prefix><NAME></tt> from the environment, else +default+.
          # The value takes the type of +default+: an Integer, a Float, +true+
          # or +false+ (<tt>1/true/yes/on</tt>), or a String; an Array default
          # splits the value on commas.
          #
          # [env]   the variable's name after the prefix, when it is not the
          #         method's (<tt>env: 'FEEDS'</tt> for a method +feed_list+)
          # [blank] +true+ when an empty value means "none" (+nil+) instead of
          #         the default
          def setting(name, default = nil, env: nil, blank: false)
            declared[:settings][name] = default
            variable = (env || name).to_s.upcase
            declared[:variables][name] = variable
            domain = self #: ClassMethods
            define_method(name) do
              # @type self: Object & Domain
              settings.fetch(name) { settings[name] = Domain.read(variable, default, blank: blank, prefix: domain.env_prefix) }
            end
          end

          # Declares the file setting +name+: like #setting, the value expanded
          # against #root.
          def path(name, default, env: nil, blank: false)
            setting(name, default, env: env, blank: blank)
            reader = instance_method(name)
            define_method(name) do
              # @type self: Object & Domain
              File.expand_path(reader.bind_call(self), self.class.root)
            end
          end

          # Declares the service +name+: an instance method that makes it with
          # the block (evaluated in the domain object) on first use.
          def service(name, &block)
            declared[:services] << name
            define_method(name) do
              # @type self: Object & Domain
              services_made.fetch(name) { services_made[name] = instance_exec(&block) }
            end
          end

          # Declares a database of the board: the file of the +path+ setting
          # +setting+, migrated by +migrations+ (Rubbs::Common::Storage::Database.migrate), named
          # +name+ (+:main+ for the first). #start opens it and binds the
          # Rubbs::Common::Storage::Model classes whose table lives in it; #databases has it.
          #
          #   path     :db, 'data/feedia.sqlite3'
          #   database :db, MIGRATIONS
          #
          # +options+ are those of Rubbs::Common::Storage::Database.open (+timeout+,
          # +transaction_mode+).
          def database(setting, migrations = [], name: :main, **options) # steep:ignore DifferentMethodParameterKind
            opening = options #: Storage::Database::options
            declared[:databases][name.to_sym] = [setting, migrations, opening]
          end

          # Declares background work that #start begins (Rubbs.background): its
          # +name+ for the log, +every+ seconds (a number, or a block evaluated
          # in the domain object, or +nil+ for once), +if+ a block (in the domain
          # object) that must answer true for the work to begin, and the other
          # options of Rubbs.background.
          def background(name, every: nil, if: nil, **options, &work)
            declared[:jobs] << [name, every, binding.local_variable_get(:if), options, work]
          end
        end

        # The value of the environment variable +name+ after +prefix+, in the
        # type of +default+; +default+ when it is not set, or empty (+nil+ for an
        # empty one with +blank+).
        def self.read(name, default, blank: false, prefix: Rubbs.config.env_prefix)
          raw = ENV.fetch("#{prefix}#{name.to_s.upcase}", nil)
          return default if raw.nil?
          return (blank ? nil : default) if raw.strip.empty?

          cast(raw.strip, default)
        end

        # +raw+ in the type of +default+ (see ClassMethods#setting).
        def self.cast(raw, default)
          case default
          when Integer     then Integer(raw, 10)
          when Float       then Float(raw)
          when true, false then %w[1 true yes on].include?(raw.downcase)
          when Array       then raw.split(',').map(&:strip).reject(&:empty?)
          else raw
          end
        end

        # The services by name, made now: what an Application and a
        # Rubbs::Petscii::Face get.
        def services
          self.class.declared[:services].to_h do |name|
            [name, public_send(name)] #: [Symbol, untyped]
          end
        end

        # The board's databases by name, opened and migrated on first use
        # (Sequel::Database each); the Rubbs::Common::Storage::Model classes are bound to them.
        def databases
          opened = @databases
          return opened if opened

          opened = self.class.declared[:databases].to_h do |name, (setting, migrations, options)|
            [name, Storage::Database.open(public_send(setting), migrations, **options)] #: [Symbol, Sequel::Database]
          end
          @databases = opened
          Storage::Model.bind(opened)
          opened
        end

        # Opens the databases, makes every service and begins the background
        # work. Rubbs.board calls it once at boot. Returns +self+.
        def start
          databases
          services
          self.class.declared[:jobs].each do |name, every, condition, options, work|
            next if condition && !instance_exec(&condition)

            seconds = every.is_a?(Proc) ? instance_exec(&every) : every
            jobs << Rubbs.background(name, every: seconds, **options) { instance_exec(&work) }
          end
          self
        end

        # The board's problems for the health probe (Rubbs::Common::Line::Health), an Array of
        # Strings, empty when it is well: by default a database that does not
        # answer. A board adds its own:
        #
        #   def health = super + (index.loaded? ? [] : ['the index is not loaded'])
        def health
          databases.filter_map do |name, db|
            db.test_connection && nil
          rescue StandardError => e
            "database #{name}: #{e.class}: #{e.message}"
          end
        end

        # Ends the board's work when the server has stopped: the background
        # work of #start is stopped and the databases are closed (SQLite folds
        # its write-ahead log back into the file). Rubbs.board calls it once, after
        # the last caller. A board that keeps more (a file it writes on a
        # timer, a connection elsewhere) ends it first and calls +super+.
        # Returns +self+.
        def stop
          drain
          @databases&.each_value(&:disconnect)
          self
        end

        # Ends the background work of #start, and nothing else: the server
        # drains (Rubbs::Common::Line::Server#drain), the board's next process does
        # that work now, while the callers still on the line keep the
        # databases. Rubbs.board calls it once. Returns +self+.
        def drain
          jobs.each(&:kill).each { |job| job.join(1) }
          jobs.clear
          self
        end

        private

        def settings = @settings ||= {}

        def services_made = @services_made ||= {}

        def jobs = @jobs ||= []
      end
    end
  end
end
