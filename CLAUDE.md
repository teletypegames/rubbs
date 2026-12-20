# CLAUDE.md

rubbs: the `rubbs` gem, a Ruby library for telnet BBS servers. `README.md` is the
user guide; the API reference is the RDoc published to the wiki at
https://wiki.teletypegames.org/rdoc/rubbs/latest/ on every release tag.

## Documenting code: write for RDoc

The API reference is generated from the source with RDoc, and CI fails below
100% coverage. Every change keeps the code fully documented:

- Every class, module, constant, attribute (`attr_*`) and public or protected
  method gets an RDoc comment directly above it. Private methods are not
  required, but document them when the behaviour is not obvious.
- Say what the thing is or does, its arguments, its return value, the
  exceptions it raises and side effects (output written to the session,
  state changed). Not its history: the why of a change goes in the commit.
- Use RDoc markup, not Markdown or YARD tags: `+code+` for a single word,
  `<tt>code with spaces</tt>`, `*bold*`, `_emphasis_`, cross-references by
  name (`Rubbs::Common::Line::Session`, `#render`), labelled lists for options:

    # Draws the window on +buffer+.
    #
    # [buffer]  the Rubbs::Modern::FrameBuffer to draw into
    # [focused] whether the window has the keyboard focus
    #
    # Returns +self+.

- Examples go in an indented block (two extra spaces after the `#`).
- One comment above an `attr_reader :a, :b` line documents all names on it;
  give each constant its own comment.
- Do not hide things from RDoc with `:nodoc:` to reach the coverage; make a
  helper `private` instead if it is not part of the API.
- Check before committing:

    rdoc -C lib          # must print 100.00% documented
    rdoc -o /tmp/bbs-doc --main README.md lib README.md   # look at the output

## Layout

`lib/rubbs/{common,modern,petscii}`: a folder is a namespace, one public
constant a file, about 250 lines at most. `petscii` and `modern` use
`common`, not each other. The tests follow it (`test/{common,modern,petscii}`).

## Types: write for RBS and Steep

`sig/` mirrors `lib/` file by file and declares every class, constant and
method, private ones too; Steep checks all of `lib/` at the strict level and
an undeclared method is an error (`bundle exec rake types`, the CI `steep`
step). A change to a method's parameters or return changes its signature in
the same commit.

- Write code Steep can follow: `class X < Data.define(...)` or
  `Struct.new(...)` without a block (a block hangs Steep 2.0.0); `case` or
  `is_a?` to narrow (`==` does not); a nil check through a local; empty
  literals annotated (`found = {} #: Hash[String, Integer]`).
- A value a board may give as a callable is tested with
  `respond_to?(:call)` (a Method object counts), then cast to the callable
  interface; never `is_a?(Proc)` in its place.
- A duck-typed board object gets an interface (`_Name`) next to its user;
  `untyped` is for parsed JSON/YAML and what a board passes through.
- Where Steep still cannot follow correct code: an inline `#: Type`, a
  `# @type var` annotation, or `# steep:ignore <Diagnostic>` naming the
  diagnostic, never a bare one. What only the check needs goes to
  `steep/stubs` (not shipped).

## Releases

The version lives in `rubbs.gemspec`. A release is a version bump commit plus an
annotated tag `vX.Y.Z` matching it; pushing the tag publishes the RDoc. CI
rejects a tag that does not match the gemspec version.
