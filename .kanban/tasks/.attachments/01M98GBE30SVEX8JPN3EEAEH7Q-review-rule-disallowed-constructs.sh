set -e
if [ "$#" -eq 0 ]; then
  exit 0
fi
for file in "$@"; do
  if [ ! -e "$file" ]; then
    printf 'sah-diagnostic: disallowed-constructs-swift found no file at %s, so its constructs are unread\n' "$file" >&2
  fi
done
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
printf '%s\n' 'only_rules:' \
  '  - implicitly_unwrapped_optional' '  - force_unwrapping' '  - force_try' \
  '  - force_cast' '  - unused_optional_binding' '  - unowned_variable_capture' \
  '  - legacy_constructor' '  - legacy_nsgeometry_functions' \
  '  - legacy_cggeometry_functions' '  - custom_rules' \
  'implicitly_unwrapped_optional:' '  severity: warning' '  mode: all_except_iboutlets' \
  'force_unwrapping:' '  severity: warning' \
  '  ignored_literal_argument_functions: ["Data(hexString:)", "NSImage(named:)", "NSURL(string:)", "UIImage(named:)", "URL(string:)"]' \
  'force_try:' '  severity: warning' \
  'force_cast:' '  severity: warning' \
  'unused_optional_binding:' '  severity: warning' '  ignore_optional_try: false' \
  'unowned_variable_capture:' '  severity: warning' \
  'legacy_constructor:' '  severity: warning' \
  'legacy_nsgeometry_functions:' '  severity: warning' \
  'legacy_cggeometry_functions:' '  severity: warning' \
  'custom_rules:' \
  '  no_direct_standard_out_logs:' \
  '    name: "Writing log messages directly to standard out is disallowed"' \
  '    regex: "(\\bprint|\\bdebugPrint|\\bdump|Swift\\.print|Swift\\.debugPrint|Swift\\.dump|_printChanges)\\s*\\("' \
  '    match_kinds: [identifier]' \
  '    message: "Do not commit print(…), debugPrint(…), dump(…) or _printChanges(), which write to standard out in release. Log to a dedicated logging system, or silence one debug-only line with // swiftlint:disable:next no_direct_standard_out_logs and the reason after it"' \
  '    severity: warning' \
  '  no_file_literal:' \
  '    name: "#file is disallowed"' \
  '    regex: "(#file\\b)"' \
  '    match_kinds: [keyword]' \
  '    message: "Instead of #file, write #fileID, or #filePath where the exact path is needed"' \
  '    severity: warning' \
  '  no_unchecked_sendable:' \
  '    name: "@unchecked Sendable is discouraged"' \
  '    regex: "@unchecked Sendable"' \
  '    match_kinds: [attribute.builtin, typeidentifier]' \
  '    message: "Instead of @unchecked Sendable, write a plain Sendable conformance or a @preconcurrency import. If the type really must be @unchecked Sendable, write // swiftlint:disable:next no_unchecked_sendable above it with the synchronization invariant that makes the type thread-safe"' \
  '    severity: warning' \
  > "$work/swiftlint.yml"
printf '%s\n' force_unwrapping force_try force_cast > "$work/product-only"
test_globs=(Tests '*/Tests')
if false &&
  swift package --scratch-path "$work/scratch" describe --type json > "$work/manifest.json" 2>/dev/null
then
  while IFS= read -r target; do
    if [ -n "$target" ]; then
      test_globs+=("$target")
    fi
  done < <(jq -r '.targets[]? | select(.type == "test") | .path' "$work/manifest.json")
fi
: > "$work/test-files"
for file in "$@"; do
  if [ ! -e "$file" ]; then
    continue
  fi
  for glob in "${test_globs[@]}"; do
    case "$file" in
      $glob/*)
        printf '%s/%s\n' "$(cd "$(dirname "$file")" && pwd -P)" "$(basename "$file")" \
          >> "$work/test-files"
        break
        ;;
    esac
  done
done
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
  printf '%s\n' 'sah-diagnostic: disallowed-constructs-swift: swiftlint cannot read .swiftlint.yml beside this rule. The run drops the project exclude list.' >&2
  lint "" "$@"
fi
cat "$work/lint.err" >&2
sed -n 's/^Could not read contents of `\(.*\)`$/sah-diagnostic: swiftlint could not read the contents of \1, so its constructs are unread/p' "$work/lint.err" >&2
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
        printf 'sah-diagnostic: disallowed-constructs-swift judged no file at %s, so its constructs are unread\n' "$file" >&2
      fi
    done
    exit 0
  fi
  exit 1
fi
jq -c --rawfile product_only "$work/product-only" --rawfile test_files "$work/test-files" '
  ($product_only | split("\n") | map(select(length > 0))) as $product_only
  | ($test_files | split("\n") | map(select(length > 0))) as $test_files
  | .[]
  | select(.rule_id != "warning_threshold")
  | select((.rule_id | IN($product_only[]) | not) or (.file | IN($test_files[]) | not))
  | {file: .file, line: .line, message: "\(.rule_id): \(.reason)"}
' "$work/report.json"
