set -e
if [ "$#" -eq 0 ]; then
  exit 0
fi
for file in "$@"; do
  if [ ! -e "$file" ]; then
    printf 'sah-diagnostic: magic-numbers-swift found no file at %s, so its literals are unread\n' "$file" >&2
  fi
done
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
printf '%s\n' 'only_rules:' '  - no_magic_numbers' \
  'no_magic_numbers:' '  severity: warning' \
  '  test_parent_classes: ["QuickSpec", "XCTestCase"]' \
  '  allowed_numbers: [0, 1, -1, 100]' > "$work/swiftlint.yml"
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
  printf '%s\n' 'sah-diagnostic: magic-numbers-swift: swiftlint cannot read .swiftlint.yml beside this rule. The run drops the project exclude list.' >&2
  lint "" "$@"
fi
cat "$work/lint.err" >&2
sed -n 's/^Could not read contents of `\(.*\)`$/sah-diagnostic: swiftlint could not read the contents of \1, so its literals are unread/p' "$work/lint.err" >&2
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
        printf 'sah-diagnostic: magic-numbers-swift judged no file at %s, so its literals are unread\n' "$file" >&2
      fi
    done
    exit 0
  fi
  exit 1
fi
jq -c '.[] | select(.rule_id == "no_magic_numbers")
       | {file: .file, line: .line, message: .reason}' "$work/report.json"
