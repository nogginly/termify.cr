# Termify Scope

Known and pending work. Items are deleted when done, never marked done. The goal
is an empty file.

Two buckets, split on one question: **is it wrong, or just untidy?**

- **Must fix** -- correctness. Shipping it is a bug.
- **Will fix** -- agreed work that is not a defect. Tidying, refactors, docs, tests.

Anything that is neither belongs in Appendix A of the relevant [design document](./design/README.md)
as deliberately unsupported, or nowhere at all.

---

## Must fix

**Draw private use characters and soft hyphens in Vision.** `Glyph.each` and
`Surface#put_glyph` leave out whatever `Char#control?` is true of, and that includes the
private use areas, where Powerline and Nerd fonts keep their icons, and U+00AD. They
vanish without a trace. Only real control characters should be left out.

---

## Will fix

**Report gather progress for line-level assembly.** `GatherEvent` covers tables
and highlighted code blocks. It does not cover a single long line arriving in
many chunks, which streams a partial line and reports nothing. Add a kind for it
only if that pause turns out to be perceptible.

**Bound query replies on Windows.** `Terminal#query_timeout` relies on
`read_timeout`, which a Windows console read is not expected to honour, so a
query nobody answers may still block there. Untested: neither Windows nor its
console has been run. `WaitForSingleObject` on the input handle before each read
is the likely fix. A Vision session is affected twice more: a lone Escape may wait
for the next key, and because the input cannot be duplicated there, the fiber
reading it outlives the session and takes the next thing typed.

**Widen syntax-highlighting coverage.** Only JavaScript has been exercised
meaningfully. Test more languages against the buffering path, and consider
upstreaming a `format_line` or resumable-tokenizer API to tartrazine.
