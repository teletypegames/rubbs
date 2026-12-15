# frozen_string_literal: true

require 'test_helper'
require 'tmpdir'
require 'rubbs/test'

# The guard lines a firewall bans by: the file of Rubbs.config.guard_log and
# the events of a wrong password, a scanner's call and a crowded address.
class GuardTest < Minitest::Test
  FAILREGEX = /\A\S+ \S+ guard (?:login_failed|locked|probe|crowded) ip=(?<host>\S+)(?: |\z)/

  def setup
    @saved = [Rubbs.config.guard_log, Rubbs.config.log_tag]
    @dir   = Dir.mktmpdir
    Rubbs.config.guard_log = File.join(@dir, 'guard.log')
    Rubbs.config.log_tag   = 'test-bbs'
  end

  def teardown
    Rubbs.config.guard_log, Rubbs.config.log_tag = @saved
    FileUtils.remove_entry(@dir)
  end

  def test_a_public_address_gets_a_line_a_filter_reads
    _, err = capture_io { Rubbs.guard(:login_failed, ip: '8.8.8.8', name: 'root admin') }
    line = lines.first
    assert_equal '8.8.8.8', line[FAILREGEX, :host]
    assert_match(/ test-bbs guard login_failed ip=8\.8\.8\.8 name=root_admin\z/, line)
    assert_match(/guard: login_failed/, err)
  end

  def test_no_line_for_a_local_address_or_a_line_key
    capture_io do
      Rubbs.guard(:probe, ip: '172.28.0.1')
      Rubbs.guard(:probe, ip: '127.0.0.1')
      Rubbs.guard(:locked, ip: 'line:abc')
      Rubbs.guard(:probe, ip: nil)
    end
    assert_empty lines
  end

  def test_no_file_without_a_guard_log
    Rubbs.config.guard_log = nil
    capture_io { Rubbs.guard(:probe, ip: '8.8.8.8') }
    refute File.exist?(File.join(@dir, 'guard.log'))
  end

  def test_an_unknown_event
    assert_raises(ArgumentError) { Rubbs.guard(:hello, ip: '8.8.8.8') }
  end

  def test_a_wrong_password_and_a_lockout
    directory = Rubbs::Test.accounts(roles: ['member'], guard: Rubbs::Common::Auth::Guard.new(per_name: 1))
    capture_io do
      directory.register('Ada', 'secret1')
      directory.log_in('ada', 'nope', caller_key: '8.8.4.4')
      directory.log_in('ada', 'secret1', caller_key: '8.8.4.4')
    end
    assert_equal(%w[login_failed locked], lines.map { |line| line.split[3] })
    assert(lines.all? { |line| line[FAILREGEX, :host] == '8.8.4.4' })
  end

  def test_a_scanners_call_is_a_probe
    server = Rubbs::Common::Line::Server.new(port: 0)
    facts  = { ip: '8.8.8.8', seconds: 0, end: :hung_up, via: 'telnet', face: 'none', naws: false }
    session = FakeSession.new
    assert server.send(:probe?, session, facts)
    refute server.send(:probe?, session, facts.merge(face: 'petscii'))
    refute server.send(:probe?, session, facts.merge(naws: true))
    refute server.send(:probe?, session, facts.merge(via: 'local'))
    refute server.send(:probe?, session, facts.merge(end: :stopped))
  ensure
    session&.fake_line&.close
  end

  def test_a_programs_call_is_no_probe
    server  = Rubbs::Common::Line::Server.new(port: 0)
    facts   = { ip: '8.8.8.8', seconds: 0, end: :hung_up, via: 'telnet', face: 'none', naws: false }
    session = FakeSession.new
    session.telnet_env[Rubbs::Common::Call::Machine::VARIABLE] = 'wj1'
    refute server.send(:probe?, session, facts)
  ensure
    session&.fake_line&.close
  end

  def test_a_crowded_address
    server = Rubbs::Common::Line::Server.new(port: 0)
    client = Object.new
    def client.write(*) = nil
    def client.close = nil
    capture_io { server.send(:refuse, client, '8.8.8.8', :crowded) }
    assert_equal '8.8.8.8', lines.first[FAILREGEX, :host]
  end

  private

  def lines
    path = Rubbs.config.guard_log
    File.exist?(path) ? File.readlines(path, chomp: true) : []
  end
end
