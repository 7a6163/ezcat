# frozen_string_literal: true

require "bundler/gem_tasks"

begin
  require "rspec/core/rake_task"
  require "rubocop/rake_task"

  RSpec::Core::RakeTask.new(:spec)
  RuboCop::RakeTask.new

  task default: %i[spec rubocop]
rescue LoadError
  # The release job installs no test gems, and still needs the tasks above.
end
