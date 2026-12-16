# -*- encoding: utf-8 -*-
# stub: anthropic 2.21.0 ruby lib

Gem::Specification.new do |s|
  s.name = "anthropic".freeze
  s.version = "2.21.0".freeze

  s.required_rubygems_version = Gem::Requirement.new(">= 0".freeze) if s.respond_to? :required_rubygems_version=
  s.metadata = { "homepage_uri" => "https://gemdocs.org/gems/anthropic", "rubygems_mfa_required" => "false", "source_code_uri" => "https://github.com/anthropics/anthropic-sdk-ruby" } if s.respond_to? :metadata=
  s.require_paths = ["lib".freeze]
  s.authors = ["Anthropic".freeze]
  s.date = "2026-12-14"
  s.email = "support@anthropic.com".freeze
  s.extra_rdoc_files = ["README.md".freeze]
  s.files = ["README.md".freeze]
  s.homepage = "https://gemdocs.org/gems/anthropic".freeze
  s.licenses = ["Apache-2.0".freeze]
  s.required_ruby_version = Gem::Requirement.new(">= 3.2.0".freeze)
  s.rubygems_version = "3.4.19".freeze
  s.summary = "Ruby library to access the Anthropic API".freeze

  s.installed_by_version = "4.0.20".freeze

  s.specification_version = 4

  s.add_runtime_dependency(%q<base64>.freeze, ["~> 0.1".freeze])
  s.add_runtime_dependency(%q<connection_pool>.freeze, [">= 2".freeze, "< 4".freeze])
  s.add_runtime_dependency(%q<opentelemetry-api>.freeze, [">= 1.2.4".freeze, "< 2".freeze])
  s.add_runtime_dependency(%q<standardwebhooks>.freeze, ["~> 1.0".freeze])
end
