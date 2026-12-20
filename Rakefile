# frozen_string_literal: true

require 'English'
require 'rake/testtask'
require 'yaml'

Rake::TestTask.new(:test) do |t|
  t.libs << 'test'
  t.pattern = 'test/**/*_test.rb'
  t.warning = false
end

desc 'Check lib/ against the signatures in sig/'
task :types do
  sh 'bundle exec rbs collection install --frozen'
  sh 'bundle exec rbs -I sig -I steep/stubs validate'
  shipped = YAML.load_file('sig/manifest.yaml')['dependencies'].map { |library| "-r #{library['name']}" }.join(' ')
  sh "bundle exec rbs -I sig #{shipped} --collection rbs_collection.yaml validate"
  log = `bundle exec steep check 2>&1`
  puts log
  abort 'steep crashed on a file (FATAL in its log), so that file was not checked' if log.include?('FATAL')
  abort 'steep check failed' unless $CHILD_STATUS.success?
end

task default: :test
