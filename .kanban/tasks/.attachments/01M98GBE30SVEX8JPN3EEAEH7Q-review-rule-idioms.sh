set -e
if [ "$#" -eq 0 ]; then
  exit 0
fi
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
probe=sah-probe.swift
printf '%s\n' AlwaysUseLiteralForEmptyCollectionInit \
  DontRepeatTypeInStaticProperties NoVoidReturnOnFunctionSignature \
  ReplaceForEachWithForLoop UseLetInEveryBoundCaseVariable \
  UseShorthandTypeNames UseSynthesizedInitializer | sort -u > "$work/allowed"
allowed="$(paste -s -d'|' - < "$work/allowed")"
if [ -z "$allowed" ]; then
  printf 'idioms-swift: the tag allowlist is empty, so no file was judged\n' >&2
  exit 1
fi
{
  printf '{"rules":{'
  sed -e 's/.*/"&":true/' "$work/allowed" | paste -s -d, -
  printf '}}\n'
} > "$work/rules.json"
for file in "$@"; do
  if [ ! -e "$file" ]; then
    printf 'sah-diagnostic: idioms-swift found no file at %s, so its declarations are unread\n' "$file" >&2
    continue
  fi
  if [ ! -f "$file" ] || [ ! -r "$file" ]; then
    printf 'sah-diagnostic: idioms-swift declined %s: the path is not a readable file\n' "$file" >&2
    continue
  fi
  status=0
  swift format lint --strict --configuration "$work/rules.json" \
    --assume-filename "$probe" - < "$file" > /dev/null 2> "$work/lint.err" || status=$?
  : > "$work/kept"
  : > "$work/refused"
  awk -v file="$file" -v probe="$probe" -v allowed="$allowed" \
    -v kept="$work/kept" -v refused="$work/refused" '
    BEGIN {
      total = split(allowed, names, "|")
      for (i = 1; i <= total; i++) keep[names[i]] = 1
      opening = probe ":"
      size = length(opening)
    }
    {
      at = index($0, opening)
      rest = at > 0 ? substr($0, at + size) : ""
      if (at == 0 || match(rest, /^[0-9]+:[0-9]+: error: /) == 0) {
        print $0 > refused
        next
      }
      split(substr(rest, 1, RLENGTH), part, ":")
      mark = substr(rest, RLENGTH + 1)
      if (mark !~ /^\[[A-Za-z]+\] /) {
        print rest > refused
        next
      }
      shut = index(mark, "]")
      tag = substr(mark, 2, shut - 2)
      if (tag in keep) {
        print file ":" part[1] ": " tag ": " substr(mark, shut + 2) > kept
      }
    }' "$work/lint.err"
  trouble="$(sed -n '1p' "$work/refused")"
  if [ -n "$trouble" ] || { [ "$status" -ne 0 ] && [ "$status" -ne 1 ]; }; then
    printf 'sah-diagnostic: idioms-swift declined %s: %s\n' \
      "$file" "${trouble:-swift format exited $status}" >&2
    continue
  fi
  cat "$work/kept"
done
