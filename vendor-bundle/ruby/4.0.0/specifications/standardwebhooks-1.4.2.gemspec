# -*- encoding: utf-8 -*-
# stub: standardwebhooks 1.4.2 ruby lib

Gem::Specification.new do |s|
  s.name = "standardwebhooks".freeze
  s.version = "1.4.2".freeze

  s.required_rubygems_version = Gem::Requirement.new(">= 0".freeze) if s.respond_to? :required_rubygems_version=
  s.metadata = { "allowed_push_host" => "https://rubygems.org", "bug_tracker_uri" => "https://github.com/standard-webhooks/standard-webhooks/issues", "documentation_uri" => "https://github.com/standard-webhooks/standard-webhooks/blob/main/libraries/ruby/README.md", "homepage_uri" => "https://www.standardwebhooks.com/", "source_code_uri" => "https://github.com/standard-webhooks/standard-webhooks/tree/main/libraries/ruby" } if s.respond_to? :metadata=
  s.require_paths = ["lib".freeze]
  s.authors = ["Standard Webhooks".freeze]
  s.date = "1980-01-02"
  s.licenses = ["MIT".freeze]
  s.required_ruby_version = Gem::Requirement.new(">= 3.3".freeze)
  s.rubygems_version = "3.6.9".freeze
  s.summary = "Library for creating and verifying webhook signatures for the Standard Webhook spec.".freeze

  s.installed_by_version = "4.0.20".freeze

  s.specification_version = 4

  s.add_runtime_dependency(%q<base64>.freeze, ["~> 0.3.0".freeze])
  s.add_development_dependency(%q<bundler>.freeze, [">= 2.2.10".freeze])
  s.add_development_dependency(%q<rake>.freeze, ["~> 13.0".freeze])
  s.add_development_dependency(%q<rspec>.freeze, ["~> 3.2".freeze])
end
