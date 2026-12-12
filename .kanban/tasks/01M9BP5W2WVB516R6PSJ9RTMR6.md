---
assignees:
- claude-code
position_column: done
position_ordinal: fffffffff580
title: Glob pages with no full walk and sort for each page
---
From the Rust-cap lane (branch remove-rust-caps e59a437d), as the coordinator asked. Today each glob page walks the whole search folder and sorts every match again, then cuts one page. For one million matching files, that is about one million paths and `Match` values, an O(n log n) sort and about one million page keys: on the order of 100–200 MB for the call, freed when it returns. So the time and memory of each page grow with the tree, not with the page. Nothing is lost: `total` counts every match, and `nextCursor` reaches each one.
- [ ] A walk that keeps only the best `first` matches past the cursor (a bounded heap in the cursor's sort order: time descending, then path descending), so that memory grows with the page and not with the tree.
- [ ] `total` stays exact, or it becomes null where a count is costly (the page standard), and that is stated.
- [ ] A test with a counting fake file lister shows that one page holds at most `first` + 1 matches.
- [ ] Also open: `Query.glob` keeps the field `files`; it is not a `<Noun>Page` with `items`. Decide this with the files group.
#files