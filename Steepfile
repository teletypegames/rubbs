# frozen_string_literal: true

D = Steep::Diagnostic

target :lib do
  signature 'sig', 'steep/stubs'
  check 'lib'
  collection_config 'rbs_collection.yaml'
  configure_code_diagnostics(D::Ruby.strict) do |severity|
    severity[D::Ruby::UndeclaredMethodDefinition] = :error
    severity[D::Ruby::FallbackAny] = :error
    severity[D::Ruby::UnknownConstant] = :error
  end
end
