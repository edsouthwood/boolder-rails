# Run with bin/ci before opening or merging a PR: the same checks GitHub CI runs, locally.
# Stops at the first failure (the steps after it are skipped): the first failure is the one
# worth reading, and the rest are often knock-on noise.
CI.run do
  steps = [
    [ "Style: Ruby", "bin/rubocop" ],
    [ "Security: Brakeman", "bin/brakeman --quiet --no-pager --exit-on-warn --exit-on-error" ],
    [ "Security: Gem audit", "bin/bundler-audit check --update" ],
    [ "Security: Importmap audit", "bin/importmap audit" ],
    [ "Tests: JavaScript", "bin/jstest" ],
    [ "Tests: Rails", "bin/rails test" ]
  ]

  steps.each do |title, command|
    if success?
      step title, command
    else
      puts "\nSkipped #{title}: an earlier step failed"
    end
  end

  if success?
    heading "All checks passed", "Ready for a PR"
  else
    failure "CI failed", "Fix the first failure above and run bin/ci again"
  end
end
