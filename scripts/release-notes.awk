# Groups commits by conventional-commit type for scripts/release-notes.sh.
#
# Input: one commit per line, tab separated: full sha, short sha, subject
#        (oldest first). -v url=https://github.com/owner/repo
# Output:
#   ### Features
#
#   - **scope:** subject ([sha](link))
#
# A "type!:" subject, or one that mentions BREAKING CHANGE, goes under
# Breaking Changes. Earlier release commits are left out.

BEGIN {
  n = split("breaking feat fix perf docs build test other", order, " ")
  title["breaking"] = "Breaking Changes"
  title["feat"] = "Features"
  title["fix"] = "Bug Fixes"
  title["perf"] = "Performance"
  title["docs"] = "Documentation"
  title["build"] = "Build and CI"
  title["test"] = "Tests"
  title["other"] = "Other Changes"
}

$3 ~ /^chore\(release\):/ { next }

{
  subject = $3
  type = ""
  scope = ""
  bang = 0
  text = subject

  if (match(subject, /^[a-zA-Z]+(\([^)]*\))?!?: /)) {
    head = substr(subject, 1, RLENGTH - 2)
    text = substr(subject, RLENGTH + 1)
    if (head ~ /!$/) {
      bang = 1
      sub(/!$/, "", head)
    }
    if (match(head, /\(.*\)$/)) {
      scope = substr(head, RSTART + 1, RLENGTH - 2)
      head = substr(head, 1, RSTART - 1)
    }
    type = tolower(head)
  }

  group = "other"
  if (bang || subject ~ /BREAKING CHANGE/) group = "breaking"
  else if (type == "feat") group = "feat"
  else if (type == "fix") group = "fix"
  else if (type == "perf") group = "perf"
  else if (type == "docs") group = "docs"
  else if (type == "build" || type == "ci") group = "build"
  else if (type == "test") group = "test"

  # Keep the type visible where the heading does not say it.
  label = scope
  if (group == "other" && type != "") label = (scope != "" ? type "(" scope ")" : type)
  else if (group == "build" && type == "ci") label = (scope != "" ? "ci(" scope ")" : "ci")

  line = (label != "" ? "- **" label ":** " : "- ") text " ([" $2 "](" url "/commit/" $1 "))"
  items[group] = items[group] line "\n"
}

END {
  first = 1
  for (i = 1; i <= n; i++) {
    g = order[i]
    if (items[g] == "") continue
    if (!first) printf "\n"
    first = 0
    printf "### %s\n\n%s", title[g], items[g]
  }
}
