# frozen_string_literal: true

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
  sh 'bundle exec steep check'
end

task default: :test
