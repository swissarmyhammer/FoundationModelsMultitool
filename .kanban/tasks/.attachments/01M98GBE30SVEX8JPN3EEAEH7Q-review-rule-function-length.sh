set -e
if [ "$#" -eq 0 ]; then
  exit 0
fi
for file in "$@"; do
  if [ ! -e "$file" ]; then
    printf 'sah-diagnostic: function-length-swift found no file at %s, so its bodies are unread\n' "$file" >&2
  fi
done
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
printf '%s\n' 'only_rules:' '  - function_body_length' \
  '  - closure_body_length' \
  'function_body_length:' '  warning: 250' '  error: 250' \
  'closure_body_length:' '  warning: 250' '  error: 250' > "$work/swiftlint.yml"
status=0
lint() {
  parent="$1"
  shift
  status=0
  if [ -n "$parent" ]; then
    swiftlint lint --config "$parent" --config "$work/swiftlint.yml" \
      --force-exclude --no-cache --quiet --reporter json "$@" \
      > "$work/report.json" 2> "$work/lint.err" || status=$?
  else
    swiftlint lint --config "$work/swiftlint.yml" \
      --force-exclude --no-cache --quiet --reporter json "$@" \
      > "$work/report.json" 2> "$work/lint.err" || status=$?
  fi
}
project=""
if [ -f .swiftlint.yml ]; then
  project=".swiftlint.yml"
fi
lint "$project" "$@"
if [ -n "$project" ] && grep -qE '^Could not read configuration:' "$work/lint.err"; then
  printf '%s\n' 'sah-diagnostic: function-length-swift: swiftlint cannot read .swiftlint.yml beside this rule. The run drops the project exclude list.' >&2
  lint "" "$@"
fi
cat "$work/lint.err" >&2
sed -n 's/^Could not read contents of `\(.*\)`$/sah-diagnostic: swiftlint could not read the contents of \1, so its bodies are unread/p' "$work/lint.err" >&2
measured=0
if [ "$status" -eq 0 ]; then
  measured=1
elif [ "$status" -eq 2 ] &&
  jq -e 'type == "array" and length > 0' "$work/report.json" >/dev/null 2>&1
then
  measured=1
fi
if [ "$measured" -eq 0 ]; then
  if grep -qE '^Error: No lintable files found at paths:' "$work/lint.err"; then
    for file in "$@"; do
      if [ -e "$file" ]; then
        printf 'sah-diagnostic: function-length-swift judged no file at %s, so its bodies are unread\n' "$file" >&2
      fi
    done
    exit 0
  fi
  exit 1
fi
jq -c '.[] | select(.rule_id == "function_body_length"
                    or .rule_id == "closure_body_length")
       | {file: .file, line: .line, message: .reason}' "$work/report.json"
