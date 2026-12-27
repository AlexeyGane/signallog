## Before

<!-- What was missing or wrong, as a user or a developer saw it. -->

## After

<!-- What is different now, in the same terms. -->

## How

<!-- One line per file or area: what changed and why. -->
- **<file or area>**: 

Deployment: <!-- What the merge deploys, and in what order; "nothing" is an answer. -->

Checks: <!-- What was run, with the result; link the evidence comment in the work item. -->

Not checked: <!-- What was not, and when it will be. -->

## Related decisions

<!-- ADR / NFR identifiers this change implements or affects, e.g. ADR 0012, NFR-DATA-01 -->

## Self-review checklist

- [ ] PR title follows Conventional Commits and references `AB#<id>`; the description repeats it
- [ ] Evidence comment is in the work item
- [ ] Affected ADRs / NFRs updated or referenced
- [ ] External sources cited by key: a footnote to the bibliography, no URL in the text; in code the key and the URL ([references standard](https://alexeygane.github.io/signallog/standards/references/))
- [ ] Every new number is a setting or a named constant, links the page that explains it and, when it comes from a source, the source itself ([coding standard, section 8](https://alexeygane.github.io/signallog/standards/coding/#8-magic-numbers-and-strings))
- [ ] Tests added or updated
- [ ] No secrets in code or configuration
- [ ] Banned APIs not suppressed without justification (`RS0030`)
- [ ] Every changed file read and its review thread resolved

<!-- AB# here links the pull request to the work item; the title alone does not.
     "Resolved" is the only word allowed before AB#: no "Closed", "Done" or "fixes". Work items are closed by hand. -->
Resolved AB#<id>
