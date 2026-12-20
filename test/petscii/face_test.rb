# frozen_string_literal: true

require 'test_helper'
require 'rubbs/test'

class PetsciiFaceTest < Minitest::Test
  class Front < Rubbs::Petscii::Face
    title 'FRONT'
  end

  def test_log_in_without_a_login_says_so_and_returns_nil
    session = Rubbs::Test::Session.new(keys: ["\r"])
    face = Front.new(session)
    assert_nil face.log_in
    assert_includes session.output, 'Nobody logs in on this board.'
  end
end
