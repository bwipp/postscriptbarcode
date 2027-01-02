# Barcode Writer in Pure PostScript (Contributing)

This document is authoritative for both human contributors and automated tools.

All constraints are intentional and reflect hard-won experience with PostScript
performance, RIP compatibility, and maintenance risk.


## Background

PostScript library generating 100+ barcode formats entirely within PostScript, executed by printer/RIP.

Performance, execution cost, and interpreter compatibility are critical.


## Contribution Rules and Constraints

These must be followed, otherwise you must be prepared to defend your choices:

- Create atomic, logical commits that complete one task.
- If a file is updated then its copyright date should be bumped. Ensure that the current year is used.
- Create an entry in CHANGES for each user-visible change, one line per distinct user-visible impact: a fix that both stops an error and corrects output gets two lines. If the current change block has been published, create a new block dated "XXXX-XX-XX". Observe the layout and style of pre-existing contents.
- Unless the changes are tiny and consistent, there should be one commit per updated resource.
- Use sparse comments explaining "why" not "how".
- Ensure that code comments describe only the current code and do not reference changes made with respect to old code - that's what commit descriptions are for.
- New code should match existing idioms. Complex encoders such as QR Code are the best source of idiomatic code.
- Maintain existing user API (encoder interfaces and metadata).
- Prefer derived values over opaque constants so that the code is auditable, unless prohibitively expensive (even for lazy init).
- Static data should be hoisted out of the main procedure, and deferred with lazy initialisation if it must be derived
- Static and cached structures should be `readonly` by the time they are used in the main procedure
- Prefer stack work over dictionary heavy code, especially in hot loops.
- Do not replace stack-based logic with dictionary-heavy abstractions.
- Do not refactor for readability at the expense of execution cost.
- Do not assume GhostScript-only execution. Assume modern implementation limit, and warn when approaching those limits:
  - Integer representation may be 32- or 64-bit. Do not assume overflow or promotion at 32-bit. Encoders that require 64-bit integers should detect this and exit gracefully.
  - Maximum of 65535 entries within dictionaries, arrays, and on the stack. (Assume user might already have entries on the stack.)
  - Maximum string length of 65535 characters. Maximum name length of 127 characters.
  - Where an allocation could exceed these limits, wrap it with a `stopped` guard (see Implementation Limit Guards below).
- Integer literals in source code must not exceed the signed 32-bit range (−2147483648 to 2147483647). The packager encodes integers as 32-bit binary tokens; larger values are silently corrupted. Compute large values at define time from small operands and reference via `//name` (see Packager Integer Limitation below).
- Tests should be extended to cover any error conditions raised by new code.


## Additional AI rules

- Do not push commits or rewrite history.
- Always search for and follow pre-existing patterns before writing code. Warn if the existing pattern does not appear to follow best practise.
- Warn about potential issues such as potential performance regressions in hot paths.
- Warn about potentially incorrect code when introducing new idioms involving stack-based constructions.
- Don't ever `git reset` to try to rewrite history when there is a risk of losing recent work.
- Backup work before running irreversible commands such as `sed` against a large number of files.
- Interview the user regarding significant design choices.
- To analyse barcode image output, generate a PNM image (that can be directly interpreted) using `contrib/development/make_image.sh pnm <encoder> <data> [options] > output.pnm`. Requires `build/monolithic/barcode.ps` (i.e. run `make` first).


## AI Observations

- Stack-based code is error-prone to write: trace the stack contents through any sequence you write or edit, annotating with `% ...` comments where it helps.
- Inserting code into existing stack-based code shifts the operands of later `index` and `roll`; recompute every one that the insertion affects.
- Find an existing pattern for the construction and apply it, rather than inventing a new idiom.


## Build

### Commands

- `make -j $(nproc)`                           - Build all distribution targets (resource, packaged_resource, monolithic, monolithic_package)
- `make -j $(nproc) test`                      - Run all tests; should be ran before declaring a code change complete
- `make clean`                                 - Clean
- `make build/standalone/<encoder>.ps`         - Build standalone encoder
- `make build/standalone_package/<encoder>.ps` - Build packaged standalone encoder
- `make syncsyntaxdict`                        - Sync gs1process.ps.src with latest upstream GS1 Syntax Dictionary
- `make -C wikidocs -f __pandoc/Makefile pst-barcode-docs` - Generate pst-barcode-doc.tex for pst-barcode LaTeX package

Note: On MacOS it's `sysctl -n hw.ncpu` instead of `$(nproc)`.

Build requires Ghostscript (`gs`) in `PATH` and Perl.

Quick iteration when developing a resource (with custom invocation):

```bash
make build/resource/Resource/uk.co.terryburton.bwipp/qrcode && \
gs -q -dNOSAFER -dNOPAUSE -dBATCH -sDEVICE=nullpage -I build/resource/Resource \
  -c '10 10 moveto (Hello World) () /qrcode /uk.co.terryburton.bwipp findresource exec'
```

Or (with a debug option):

```bash
make build/resource/Resource/uk.co.terryburton.bwipp/qrcode && \
gs -q -dNOSAFER -dNOPAUSE -dBATCH -sDEVICE=nullpage -I build/resource/Resource \
  -c '/uk.co.terryburton.bwipp.global_ctx << /enabledebug true >> def' \
  -c '10 10 moveto (Hello World) (debugcws) /qrcode /uk.co.terryburton.bwipp findresource exec'
```

Or (with standard tests):

```bash
make build/resource/Resource/uk.co.terryburton.bwipp/qrcode && \
gs -q -dNOSAFER -dNOPAUSE -dBATCH -sDEVICE=nullpage -I build/resource/Resource \
        -f tests/ps_tests/test_utils.ps -f tests/ps_tests/qrcode.ps.test
```

### Terminology

"Packaging" refers to PostScript resources processed (by the build system's
"packager") into a form easier to distribute but is harder to debug:

- Efficient byte-based encodings for numbers and operators
- Compressed numeric/string arrays
- ASCII85-wrapped output (watermarked)
- Results in ~30-50% smaller files

**Packager Integer Limitation:** The packager encodes integers as signed 32-bit
binary tokens. Literals outside that range are silently corrupted. Compute
large values at define time from small operands and reference via `//name`.

"Global context" is an optional dictionary configured in **global VM**
containing optional keys that affect the behaviour of BWIPP:

- `preload`              - Perform eager initialisation of normally lazy variables during resource definition
- `enabledebug`          - Allow the user to set debug options (e.g. `debugcws`), for development purposes
- `enabledontdraw`       - Allow the user to set dontdraw, in case they are providing custom renderers
- `hooks`                - Dictionary of hook procedures for debugging purposes, including profiling
- `named_colors`         - Dictionary of color names that color options accept
- `default_*`            - Defaults for options that the user does not set, e.g. `default_barcolor` (renderers), `default_modunit` (matrix encoders)
- `loosespec`            - Enable best-fit specification mode globally (implies `strictspec`, lenient)
- `strictspec`           - Enable strict physical specification mode globally
- `propspec`             - Enable proportional specification mode globally (linear only)
- `<resource>.<setting>` - Settings of one resource, e.g. `dotcode.maxrows`, `qrcode.coeffscachemax`

Keys are read on each call, so that they apply to resources already loaded,
except those that shape what a resource builds when it is defined: `preload`,
`hooks` and the FIFO cache parameters, which must be set before the resource
is loaded.

For example:

```postscript
currentglobal
true setglobal
/uk.co.terryburton.bwipp.global_ctx << /preload true >> def
setglobal
```

### Directory Structure

Core library:

- `src/*.ps.src`                          - PostScript resource source files
- `src/uk.co.terryburton.bwipp.upr`       – PostScript resource index mapping resource names to file paths; required by Distiller and used by the build system to enforce resource order in monolithic and standalone outputs
- `tests/ps_tests/*.ps.test`              - PostScript test files

Build scripts:

- `build/make_resource.pl`                - Resource builder (invokes GhostScript)
- `build/make_deps.pl`                    - Dependency rule generator (creates .d files)
- `build/make_monolithic.pl`              - Monolithic resource assembler
- `build/make_standalone.pl`              - Standalone file assembler (supports multiple encoders)

Automatic build outputs:

- `build/resource/`                       - `make resource`: Unpackaged resources
- `build/packaged_resource/`              - `make packaged_resource`: Packaged resources
- `build/monolithic/barcode.ps`           - `make monolithic`: All encoders combined
- `build/monolithic_package/barcode.ps`   - `make monolithic_package`: Packaged monolithic

On-demand build outputs:

- `build/standalone/<encoder>.ps`         - Standalone encoder containing all required resource dependencies
- `build/standalone_package/<encoder>.ps` - As above, but packaged


## Code structure

### Resource Source File Structure

Each resource source file has a similar structure:

1. **Header comments**
   - Project name and URL
   - VIM modeline
   - Copyright notice (year should be maintained)
   - License text

2. **Metadata comments**
   - Declares dependencies between resources (for assembling monolithic resources)
   - For encoders, gives example data (see Encoder Metadata below)

3. **Allocation mode setup**
   - Object storage placed in global VM
   - Executable arrays packed for efficiency

4. **Dependent resource loading**
   - Uses `findresource` to load dependencies into working dictionary

5. **Hooks setup**
   - Call `setuphooks` to create encoder-specific or generic hook procedures
   - Enables profiling and debugging via global context hooks
   - Every encoder defines its before and after hooks and calls each;
     `tests/test_hooks` holds it to this

6. **Static data structures**
   - Plain definitions of literal structured data (arrays and dicts)
   - Runs once during resource definition, with values immediately referenced by main procedure; allocate once during initialisation, then reuse at runtime
   - Names MUST be prefixed with the resource name (e.g., `encoder.charmap`) - the Makefile extracts all `//name` references to populate the packager's atload template, requiring globally unique names
   - `//name` immediate references are resolved at parse time, embedding the value directly into procedures
   - Embedded procedures should have explicit `bind`, which runs once at resource definition
   - Only procedures needed outside the main procedure belong here: builders of static data, helpers of the lazy initialisation procedure, and FIFO cache generators
   - Must be marked `readonly`

7. **Initialisation of any FIFO caches**
   - Definition of cache capacity parameters and loading of parameter overrides from global context
   - Definition of a generator procedure and a cardinality function
   - Executing the `fifocache` resource to return a named "FIFO cache object"

8. **Lazy initialisation procedure**
   - Data that must be computed (expensive) and is deferred until first execution
   - First run derives and stores values (in global VM); subsequent runs load cached values
   - Embedded procedures do not require `bind` (propagates from outer procedure)

9. **Main procedure**
   - Exported by the resource and called on demand
   - Uses immediate references to static data
   - Calls lazy initialisation procedure
   - Makes use of any named FIFO caches by executing their `fetch` method
   - Defines its helper procedures with `/name { ... } def`, each placed just before the code that uses it so that the code reads in order
   - Helper procedures have no `bind` of their own: binding the main procedure binds them, whereas a `bind` within it would execute on every call
   - Bind the main procedure whilst inhibiting binding of non-standard operators defined on some RIPs, i.e. `barcode`

10. **Resource definition**
    - Define the main procedure as a resource

11. **Allocation mode restore**
    - Return to previous defaults


### Encoder Metadata

Encoder source files contain metadata comments:

```postscript
% --BEGIN ENCODER encodername--
% --DESC: Human-readable description
% --EXAM: example input data
% --EXOP: example options
% --RNDR: renlinear|renmatrix|renmaximatrix
% --FMLY: Family Name
% --REQUIRES preamble raiseerror [other deps...]
% --END ENCODER encodername--
```

`REQUIRES` lists dependencies of the resource in order. It is used by the build
system and is API for users that want to assemble the resources into a PS file
prolog. It is not transitive: If must list the recursive dependencies of all
required resources.

`DESC` and `FMLY` apply only to encoders. Utility resources (e.g. `preamble`,
`raiseerror`, renderers) intentionally omit both. Internal encoders (e.g.
`gs1-cc`, `raw`, `daft`) intentionally omit `FMLY`, which groups encoders into
families for the C library API.


### Resource output file structure

Built resource files have a similar structure to their source files, with their
source (packaged or otherwise) wrapped by comments that follow the PostScript
language Document Structuring Conventions.

- `BeginResource:` DSC comment contains VM memory usage that is measured by the build system per-resource by pre-loading all dependencies before measurement, so each resource's VMusage reflects only its own consumption.

Monolithic outputs contain comments that feature a `--BEGIN/END TEMPLATE--` marker pair that users can use to splice the relevant contents into the prolog of a PS document.


### Lazy Initialisation Pattern

```postscript
/resource.latevars dup 16 dict def load /init {
    currentglobal
    true setglobal  % Lazy vars must be in global VM, like resource definitions

    //resource.latevars begin

    %
    % Derived data computed here (e.g., Reed-Solomon tables, lookup dicts)
    %
    /charvals 256 dict def
    % ... populate charvals ...
    /charvals charvals readonly def

    %
    % Redefine /init to just load cached values on subsequent calls
    %
    /init { //resource.latevars {def} forall } def

    end

    //resource.latevars /init get exec

    setglobal
} bind put

/uk.co.terryburton.bwipp.global_ctx dup where {  % Do eager initialisation, if desired
    exch get /preload known {//resource.latevars /init get exec} if
} {pop} ifelse

%
% latevars procedure is called in main procedure, **after** options processing
%
% User must not be able to override variables defined in latevars via options.
%
/resource {
   % Options processing code
   ...
   //resource.latevars /init get exec
   ...
}
```

### Resource Registration

Resources are registered to the `/uk.co.terryburton.bwipp` category:

```postscript
/encodername dup load /uk.co.terryburton.bwipp defineresource pop
```

Dependencies are loaded at the start of the resource definition:

```postscript
N dict
dup /raiseerror dup /uk.co.terryburton.bwipp findresource put
dup /parseinput dup /uk.co.terryburton.bwipp findresource put
begin
    % resource definitions using //raiseerror, //parseinput
end
```


### Main Procedure Structure

Example for an encoder:

```postscript
/encoder {
    20 dict begin
    {  % stopped context for error cleanup

    %
    % 1. Option defaults
    %
    /dontdraw false def
    /parse false def
    /option1 defaultvalue def

    %
    % 2. Process input
    %
    % Options are processed before the data is named, so that no option can
    % overwrite it, and the data is dropped if processing raises an error
    {null /apply //processoptions exec} stopped {pop stop} if
    /options exch def
    /modunit 1 def  % Not an option
    /barcode exch def

    %
    % 3. Initialize lazy computation
    %
    //encoder.latevars /init get exec

    %
    % 4. Validation (with early return on error)
    %
    barcode () eq {
        /bwipp.encoderEmptyData (Data must not be empty) //raiseerror exec
    } if

    %
    % 5. Apply AST spec overrides and resolve physical specification
    %
    /encoder ast /apply_ast //render exec not { //raiseerror exec } if
    /resolve_strictspec //render exec

    %
    % 6. Main encoding logic using //encoder.staticdata and loaded data from latevars
    %
    % The barcode generation process is typically some variation of these steps:
    %   - High-level encoding to codewords
    %   - Termination and padding
    %   - Symbol size selection
    %   - Blocking data for Reed-Solomon ECC generation
    %   - Matrix construction with fixtures
    %   - Data layout in matrix
    %   - Mask evaluation and selection
    %   - Function module placement
    %

    % Helper procedures are defined just before their use, without bind
    /addtobits {  % bitstring ->
        dup bits j 3 -1 roll putinterval
        length j add /j exch def
    } def

    /bits 1000 string def
    /j 0 def
    (0011) addtobits

    %
    % 7. Resolve bar height from spec (linear only, before bhs/bbs construction)
    %
    /resolve_height //render exec

    %
    % 8. Build output dictionary
    %
    <<
        /ren /renlinear  % or /renmatrix, /renmaximatrix
        % /sbs [...]     % 1D: space-bar-space widths
        % /pixs [...]    % 2D: row-major pixel array
        /strictspec strictspec
        /xdim xdim
        /xmin xmin
        /xmax xmax
        /modunit modunit
        /opt options
    >>

    %
    % 9. Conditional rendering
    %
    dontdraw not //renlinear if

    } stopped {end stop} if  % Prevent dict stack leak on error
    end
}
[/barcode] {null def} forall  % Inhibit binding of non-standard operators defined on some RIPs
bind def
/encoder dup load /uk.co.terryburton.bwipp defineresource pop
```


### Resource calling pattern and error handling

Upon encountering an error, a resource shall clean up **only** its own stack
entries and then call the `raiseerror` procedure. This halts execution and
results in either a custom error handler or a user-provided `stopped` context
being run.

To avoid orphaning stack entries when a resource does not run to completion — such
as when another resource invokes `raiseerror` — resources must execute other
resources only with a clean stack.

More generally, a resource must never leave its own entries on the stack across
a call that can raise an error, whether to another resource or to a helper such
as `render`. Compute the value first and name it afterwards:

```postscript
% Bad: /height is orphaned if resolve_height raises an error
/height /resolve_height //render exec def

% Good
/resolve_height //render exec /height exch def
```

The same holds for a `mark` or `[` whose elements come from calls that can
raise an error (see "Array Extension in Loops" below), and for the graphics
state: a resource that calls a renderer within its own `gsave` restores the
graphics state before re-propagating an error (see `swissqrcode`):

```postscript
gsave
...
{ //renmatrix exec } stopped { grestore stop } if
grestore
```

To avoid leaving entries on the dict stack when an error is raised, each
resource's `stopped` context catches the `stop` from `raiseerror`, and then
runs `{end stop}` to close the dictionary and re-propagate.

An example is "wrapper encoders" that delegate to another encoder:

```postscript
% Good: /args is only pushed after inner encoder succeeds
barcode options << >> [] //innerencoder //callencoder exec /args exch def
```

### Calling an Inner Encoder

A wrapper encoder calls an inner encoder only through `callencoder`, which
gives the inner encoder a copy of the options and returns its structure with
the wrapper's own options as `opt`, which the renderer reads:

```postscript
data options changes flags //innerencoder //callencoder exec /args exch def
```

`changes` is a dictionary of options to set for the inner encoder, or to
remove with `null`, such as `(format) (rectangle)` for a variant or
`(parsefnc) true` for data that the wrapper has written with `^FNC1`. Each
change is an option name, as a string, and a value of one token, computed
beforehand where it takes more, and names an option that the inner encoder
declares, or an encoder to which it hands the options. A change reaches no
renderer, since the structure's `opt` is the wrapper's `options`: a render
option that the wrapper's own structure needs, such as text placement, is put
in `options` itself, so that it reaches `opt`.

A wrapper that does what an option of its inner encoder would do, such as
adding a check digit, sets that option off in `changes`, so that the user's
option does not do it again. Every other option reaches the inner encoder as
the user gave it, so a default that the wrapper declares is not the inner
encoder's: where the two declare an option with different defaults, the
wrapper reads the option itself, or sets it in `changes`.

`tests/ps_tests/wrappers.ps.test` states, for each option of an inner encoder
that changes what is encoded (`includecheck`, `includecheckintext`,
`validatecheck`, `parse`, `parsefnc`, `utf8`, `assumeeci`), whether the
user's option applies or is ignored, for each wrapper that passes the user's
options and neither reads the option itself and sets it nor removes it with a
flag, and tests each. A wrapper that hands its hosts only the options named in
a list, as `aztecmesas.hostopts` does, lists every such option that a host
declares, other than `includecheckintext`, as it draws none of its hosts'
text.

`flags` states what the wrapper has done, which the inner encoder must not do
again:

- `/inputprocessed`: the data passed is not the user's data, or a part split
  from it, since the wrapper decoded or built it, so the user's input options
  (`parse`, `parsefnc`, `utf8` and, with `utf8` given or by `default_utf8`,
  `assumeeci`) are removed; `assumeeci` without `utf8` is passed on, so that
  an inner encoder that takes it refuses it, as it would if called directly.
  `eci` is removed too: `eci=auto` is dropped, and an ECI number is refused
  (`bwipp.eciWithBuiltData`). A wrapper that builds its data from the user's and takes `utf8` converts
  the data itself, as `mailmark` does with `parseinput`; one that does not
  take `utf8` takes the data as given. A wrapper that only checks or lints the user's data, even
  with `parse` honoured, and passes it on unchanged gives no flag, leaving the
  inner encoder to decode and convert the data as the user gave it. Either way
  the data is converted once, and the options that reach the renderer keep
  `utf8`, so that it converts the text. The inner encoder takes no `utf8` or
  `assumeeci` from `global_ctx`.
- `/passspec`: the wrapper resolved the spec, possibly from an AST that only
  it knows (see "Wrapper framework" below), and the inner encoder draws the
  whole symbol to it. The wrapper declares the spec options, `width` and
  `height` as its inner encoder declares them, with the same defaults, so
  that it checks and resolves each of them as the inner encoder would; the
  inner encoder is given each resolved value, read from the wrapper's current
  dictionary, in place of the user's. The inner encoder takes no spec mode
  from `global_ctx` and does not check the spec options against one another,
  for orphans or against `width` and `height`.
- `/specresolved`: the wrapper resolved the spec and sizes the symbol itself,
  and the inner encoder draws a part of it, such as an add-on (ean13), a row
  (codablocka), the host symbol (aztecmesas, d3aqr) or a composite's 2D
  component: it is given none of the user's spec options and takes no spec
  mode from `global_ctx`.

`callencoder` sets the markers that the inner encoder finds with `where`,
`_dontdraw` (return the structure; do not render), for either spec flag,
`_specresolved`, and for `/inputprocessed`, `_inputprocessed`, in a dictionary
of its own that it closes when the inner encoder returns or raises an error. A
host program may set `_dontdraw` to encode once and render the structure
itself; it must not set `_specresolved` or `_inputprocessed`.

A wrapper that builds a structure of its own puts `/opt options` in it.
`tests/test_wrappers` holds every wrapper to these rules, and holds
`tests/ps_tests/wrappers.ps.test` to name every option that it must and no
other.


### Implementation Limit Guards

When an encoder's input can cause an internal allocation (string, array or
dictionary) to exceed the guaranteed PostScript implementation limits, the
allocation must be wrapped with `stopped` to catch the error gracefully.
GhostScript has higher limits so these guards may only trigger on other
interpreters.

The guard must pop the failed size operand left on the stack by `stopped` and
raise a descriptive error:

```postscript
barcode length 8 mul { string } stopped {
    pop /bwipp.encoderInputTooLarge (Input data exceeds implementation limits) //raiseerror exec
} if /bits exch def
```


## User API

```postscript
<barcode data string> <options string or dict> /<encoder> /uk.co.terryburton.bwipp findresource exec
```

Example:
```postscript
10 10 moveto
(\(01\)09521234543213(3103)000123)      % Data: Note quoting of parentheses
(segments=4 includetext alttext=TEST)   % Options
/databarexpandedstacked                 % Encoder
/uk.co.terryburton.bwipp findresource exec
showpage
```


### Options Processing (`processoptions.ps.src`)

- Accepts space-separated `key=value` pairs or just `key` (to set boolean to true)
- Options update corresponding PostScript variable in the current dictionary, only if it exists
- Values are type checked against the option's default value type, otherwise error is raised
- A dictionary of options is copied, so the caller's dictionary is left unchanged and may be read-only, and a resource may alter the dictionary that is returned


### Barcode Data Parsing (`parseinput.ps.src`)

Options `parse` and `parsefnc` preprocess data to allow denoting ASCII control characters and non-data characters (FNC1-4, ECI) as printable text

- Uses `^` as escape character:
  - `^NUL`, `^000`-`^255` (with `parse` option)
  - `^FNC1`, `^ECInnnnnn` (with `parsefnc` option)

GS1 AI syntax is first processed by `gs1process.ps.src` before regular parsing


### GS1 Application Identifier Syntax and GS1 DigitalLink Processing (`gs1process.ps.src`)

Processes GS1 data and validates against the [GS1 Barcode Syntax Dictionary](https://github.com/gs1/gs1-syntax-dictionary),
which describes each Application Identifier's format specification (component
data types and lengths), and component validation rules (using "linters").

The `contrib/development` directory contains:

- `gs1-syntax-dictionary.txt` - Local copy of the GS1 Syntax Dictionary
- `build-gs1-syntax-dict.pl` - Maintainer script to transform it into the `/gs1syntax` code structure

**Calling convention:**

For bracketed AI syntax:

```postscript
(\(01\)09521234543213\(10\)ABC123)               /ai //gs1process exec  % => ais vals fncs
```

For a GS1 Digital Link URI:

```postscript
(https://id.gs1.org/01/09521234543213/10/ABC123) /dl //gs1process exec  % => ais vals fncs
```

- `ais`  - Application Identifier strings (e.g., `[(01) (10)]`)
- `vals` - Corresponding value strings (e.g., `[(09521234543213) (ABC123)]`)
- `fncs` - Boolean array indicating which AIs require FNC1 separator (based on `contrib/development/ai_not_needing_fnc1.txt`)

`parseinput` is applied to each extracted AI value (from `vals`) of bracketed AI syntax inputs, and to the overall URI for GS1 Digital Link inputs.

GS1-enabled encoders can disable validation checks using the `dontlint` option.
With `dontlint` an encoder places no restriction on the data beyond what it
needs to run: it still refuses data that it cannot encode, with an error of
its own rather than a PostScript error.


### Conversion from UTF-8 (`fromutf8.ps.src`)

Converts text given in UTF-8 to the bytes of its characters in the character
set of an ECI, for the `utf8` option, which `parseinput` applies to each run of
literal text:

```postscript
(Gr\303\274\303\237e) 3 //fromutf8 exec  % => (Gr\374\337e)
```

- `fromutf8.targets` - The character sets with a conversion, by ECI, each with its name and a procedure giving the bytes of a character or null
- `fromutf8.lookup` - Finds a character by bisection in a table of records sorted by code point: the code point in two bytes, then the character's bytes
- `fromutf8.asciikept` - The character sets without a conversion that hold ASCII as it is, with the ASCII characters that each does not hold

Text that is not valid UTF-8 raises `bwipp.fromutf8Invalid`, and a character
that the set does not hold, or any text in a set without a conversion beyond
the ASCII it holds, `bwipp.fromutf8Unrepresentable`, naming the character.

The tables of the one-byte character sets and of GB 2312 are written by
`contrib/development/build-eci-tables.py` from Python's codecs, between the
comment lines that it names; ASCII and the C1 controls, U+0080 to U+009F, are
left out of them. Rerun it and replace those lines to change a table.

### Character Sets and ECIs (`utf8`, `assumeeci`, `eci`)

The host reads the bytes of the message in the symbology's default character
set, until an ECI in the symbol names another. The three options decide which
character set the bytes of text given in UTF-8 are in and which ECI, if any,
declares it. `parseinput` applies them, from keys that the encoder passes with
the options:

- `ecicapable` - The symbology takes ECIs, so a typed `^ECInnnnnn` (with `parsefnc`) is read as one
- `defaulteci` - The ECI of the symbology's default character set, 3 (ISO/IEC 8859-1) unless given
- `conventioneci` - The character set that the symbology's data is in by convention, where that differs from the standard's default: 26 (UTF-8) for the QR Code family
- `autoecis` - Further ECIs that `eci=auto` may choose for the symbology, after `parseinput.autoorder`: 29 (GB 2312) for Han Xin Code, whose Chinese modes compact it

Under `utf8`, each run of literal text is converted by `fromutf8` to the
character set in force: the default, the one that `assumeeci` names, or that of
the ECI before it. A `^NNN` escape is a byte and is never converted, and a
typed `^ECInnnnnn` changes the character set in force for the text after it.

- `assumeeci=convention|nnnnnn` needs `utf8`. It names the character set that
  the host is taken to assume, without an ECI in the symbol: `convention` is
  the encoder's `conventioneci`, else the default. Where the data holds text
  beyond ASCII in a set other than the default, the encoder reports the ECI as
  `assumeeci`.
- `eci=nnnnnn|auto` decides for the text before the first typed `^ECI` only,
  and writes its ECI at the start of the message. `eci=auto` needs `utf8`: it
  writes no ECI where the character set in force holds that text, and
  otherwise the first ECI whose set holds all of it, of
  `parseinput.autoorder`, then the encoder's `autoecis`, then 26. The order
  takes, for each script, the part of ISO/IEC 8859 before the Windows code
  page; CP437 (ECI 2) is never chosen.

The global context keys `default_utf8` and `default_assumeeci` set `utf8` and
`assumeeci` for every encoder (`render.global_encoder_defaults`), the second
only under `utf8`; an inner encoder called with `/inputprocessed` takes
neither. The renderer converts the text groups that it draws to ISO/IEC 8859-1
under `utf8`, whatever the data's character set.

A wrapper that builds its data refuses `eci=nnnnnn` and drops `eci=auto` (see
"Calling an Inner Encoder"), and Micro QR Code, which carries no ECI, refuses
one (`bwipp.qrcodeMicroNoECI`).

### Error Handling (`raiseerror.ps.src`)

- Errors are raised by popping stack items added by current resource, pushing a user-friendly info string and error name, then calling `raiseerror`
- Uses standard PostScript `stop` mechanism to invoke custom error handlers or a `stopped` context
- Error names typically follow pattern: `/bwipp.<resource><ErrorType>`, e.g., `/bwipp.code39badCharacter`

Example custom error handlers in `contrib/development/`:

- `error_handler_to_stderr.ps` - Writes BWIPP errors to stderr (for scripted/batch use)
- `error_handler_as_image.ps`  - Renders error message as page output (for viewers)


### Intermediate Dictionaries

Encoders create a common dictionary structure expected by their renderer:

**1D Barcodes (`renlinear`):**
```postscript
<<
    /ren /renlinear
    /sbs [1 2 1 1 ...]      % space-bar-space widths (digits 0-9)
    /bhs [0.5 0.5 ...]      % bar heights
    /bbs [0 0 ...]          % bar baseline positions
    /txt [[...] [...]]      % text elements: [string x y font size]
    /opt options
>>
```

**2D Barcodes (`renmatrix`):**
```postscript
<<
    /ren /renmatrix
    /pixs [1 0 1 0 ...]     % row-major array: 1=black, 0=white
    /pixx width             % symbol width in modules
    /pixy height            % symbol height in modules
    /opt options
>>
```

**MaxiCode (`renmaximatrix`):**
```postscript
<<
    /ren /renmaximatrix
    /pixs [...]             % 30x29 hexagon grid values
    /opt options
>>
```

Callers can access the intermediate dictionary by setting the `dontdraw` options with `enabledontdraw` set in global context.

The position, font and size in a `txt` element are used only for text that
the encoder positions itself, character by character, such as EAN-13's.
Text that the encoder aligns, by setting a `text1xalign` such as `(center)`,
is drawn by the renderer in the font and size, and at the offsets, of the
options, else of the structure, else of the renderer's defaults (Courier, 10
points, no offset). So an encoder declares a text font, size or offset of a
group that it aligns only where it sets a default of its own, which it
carries in its structure or its options; the position, font and size in its
`txt` elements are not drawn. `tests/test_text` holds every encoder to this.

Every name in a structure is read by its renderer, in the renderer's own
code or in the `render` procedures that it calls, which read from its
dictionary, or is an option of a text group, including a name that a wrapper
adds to the structure of its inner encoder. An encoder that resolves the spec
gives its renderer each resolved value that the renderer reads (`strictspec`,
`loosespec`, `xdim`, `xmin`, `xmax` and `modunit`), so that it checks the
X-dimension and fits the symbol to it. `tests/test_structures` holds every
encoder to both, and every wrapper to the first.

A renderer's options set only the names that it declares as defaults. Its
other names, such as `sbs`, `pixs`, `pixx` and `modunit`, come from the
structure alone, and a user's option of the same name is ignored. Where both
the structure and the user's options set a declared name, the user's value is
used.


### Default Normalised Units

The renderers operate in harmonised normalised units chosen for integer
pixel-locking at 72 DPI:

- **Linear (`renlinear`):** 1pt per X-dimension module (narrow bar), 72pt
  (1 inch) default bar height. At 72 DPI, 1 module = 1 device pixel.
- **Matrix (`renmatrix`):** `modunit` points per module (1pt or 2pt depending
  on symbology). Output dict `width`/`height` = `cols * modunit / 72` inches.
- **MaxiCode (`renmaximatrix`):** 1 unit per module scaled to the nominal
  0.88mm pitch (2.4945pt). Module geometry uses the specification's √3-based
  proportions; dark hexagons are the pitch less 0.12mm.

External scaling or the `width`/`height` options resize from these defaults.
The `strictspec` system (below) provides an alternative path that renders at
specification-accurate physical dimensions.


### Grid Fitting (`render.ps.src`)

`render.gridfit` snaps module boundaries to whole device pixels, eliminating
anti-aliasing artefacts in bitmap output.

**Device resolution:** When `griddpi` is provided by the caller, it is used
directly as the target resolution — no hardware probing occurs and gridfit
can operate on devices that would otherwise be skipped (e.g., nullpage).
When auto-detected (`griddpi=0`), `defaultmatrix` is queried; bogus values
cause gridfit to silently skip via the `hwxres` guard.

**Rounding modes:**
- Default: round to nearest whole pixel per module
- `width` forced (renlinear only): floor, to avoid exceeding requested width
- `strictspec` with spec bounds: smart rounding — try round first; if the
  effective X-dimension falls outside `xmin`/`xmax`, try the alternate
  direction; if neither fits, return `/errorname (info) false` to the caller

**Signature:** `magnitude xdim xmin xmax usefloor snapy /gridfit //render exec`
returns `true` on success, `/errorname (info) false` on spec violation. The
caller (renderer) is responsible for cleanup (`grestore`) before raising the
error via `raiseerror`.

**Device setup:** `render.gridsetup` performs the resolution probing, target
pixel matrix and basepoint snapping shared by all grid fitting, returning
`devpx devpy griddpi true` (target pixels per user unit per axis, and the
target resolution) or `false` when the device resolution is bogus.
`render.gridfit` builds on it; renderers with symbology-specific pixel
geometry call it directly.

**Pixel fonts:** Round and hexagonal elements that gridfit places on the
pixel grid are drawn, below a per-renderer threshold of pixels per module,
from a pixel font: the first dark column of each row, or null, for a shape
symmetric about its middle row and column. Fonts are computed in integer
arithmetic on doubled coordinates, with `render.isqrtlt` bounding circular
rows exactly at any real precision, so the bitmap is identical on every
interpreter. `render.fontrects` converts a font into the rectangles of its
bands of equal-width rows for one `rectfill`, a band reaching a row into a
wider neighbour so that bands meet without seams. Every exposed edge is moved
`render.pixelinset` (1/16 px) towards the dark side so that no edge lies on a
pixel boundary. Edges exactly on boundaries survive a decimal vector
intermediate only by luck: a PDF writer's six-decimal scale puts them a few
millionths of a pixel over, and an any-part-of-pixel rasteriser then paints
the neighbouring row. The inset is invisible at the target resolution and
keeps the round trip through PDF exact under both any-part-of-pixel and
antialiased rasterisation. A rasteriser that samples general polygons at a
pixel corner loses a row and a column of each non-rectangular outline
instead; rectangles are unaffected, and no edge placement for a polygon
satisfies both rules. At or above the threshold, paths on the same pixel
geometry are used, so the switch moves no edge by more than a pixel. Without
gridfit, output is always paths.

**MaxiCode (`renmaximatrix`):** Follows the specification's practical
printing guidance rather than uniform snapping. The module pitch X is a whole
number of target pixels, and under `strictspec` the rounding is retried the
other way when either the symbol width (29X) or the row pitch (round(X√3/2),
as an equivalent X-dimension) falls outside `xmin`/`xmax`. The CTM is then
one unit per pixel. The gap between hexagons, which carries the inkspread, is
a whole number of pixels, the finder radii are half pixels, and each hexagon
lies within half a pixel of the centre of its cell. Below
`renmaximatrix.vectorminpx` pixels per module the hexagons are pixel fonts:
the pixel centres within the module's cell of the integer lattice, inset so
that hexagons are `s` pixels apart in a row. Below
`renmaximatrix.stepfontpx` the cell has the city-block boundaries of the
specification's filling from the centre out, which keep small hexagons
tapered where Euclidean cells square them off; above it the cell is Euclidean
and diagonal neighbours at a positive gap are never 8-connected. A negative
gap moves the diagonal edges outward and adds font rows. The finder rings
sample pixel centres between half-pixel quantised radii, each ring an outer
and an inner staircase outline (`eofill`) derived for one quadrant and
reflected into the other three in a centred matrix.

**Dots (`renmatrix`):** With `dotty`, when gridfit makes modules square and a
whole number of pixels, each dot is a disc of whole-pixel diameter within
half a pixel of the module's centre: the largest disc up to the module whose
diagonal neighbours share neither an edge nor a corner, less the inkspread in
whole pixels. Below `renmatrix.dotvectorminpx` pixels per module each dot is
one `rectfill` of the disc's font; at or above, an arc of the same diameter.
From that size rasterisers agree on the width of arcs on the pixel grid,
though not on their outline, and arcs give the smaller document.

**Background:** Without a border or bearer bars the background is the quiet
zone and is drawn at its nominal size, not reduced by the inkspread. Under
gridfit its edges lie on pixel boundaries, so `render.renderborder` insets them
by `render.pixelinset`, measured with `render.gridsetup`, for the same reason
as the pixel fonts: a vector intermediate's rounding would otherwise paint the
neighbouring row or column.

**EPS safety:** When `gridfit` is not enabled (and `griddpi` is not set), no
device-dependent operators (`defaultmatrix`, `dtransform`) are executed.
`strictspec` without gridfit is fully EPS-safe. Measuring a font reads the CTM
only to cancel it within a `gsave`, by `concat` with its inverse, so that the
measurements are those of the font alone.


### Physical Specification System (`render.ps.src`, encoders)

Shared helpers in the `render` resource enable encoders to generate output at
physical specification dimensions.

**Specification modes** control how symbology dimensions relate to spec:

- **No spec** (default): 1pt per module. Encoder's default bar height.
  Modules land on pixel boundaries at 72 DPI. The user scales externally
  to reach their target X-dimension.

- **`propspec`** (linear only): 1pt per module, but bar height is derived
  from the spec ratio `hnom/xnom`, rounded to a whole number of points
  (pixel-locked). The coordinate system stays at 1pt-per-module so modules
  remain pixel-locked at 72 DPI — the user applies a single scale factor
  to hit both their target X-dimension and resolution. Silently falls back
  to default height when `hnom` is not available (harmless no-op).
  User-supplied `height` acts as a multiplier on the derived value
  (e.g. `height=1.5` for 150% of spec height; `height=1.0` is identity).
  EPS-safe.

- **`strictspec`**: The renderer scales the symbol to physical spec
  dimensions derived from `xnom` (or explicit `xdim`). Bar height is
  derived from `hnom/xnom` (not pixel-locked). The output is at the
  correct absolute size for direct placement in a page layout. Use with
  `gridfit`/`griddpi` to additionally snap to device pixels for bitmap
  output. EPS-safe without gridfit. `gridfit` without explicit `griddpi`
  probes the device via `defaultmatrix`/`dtransform` (not EPS-safe).
  Strict: errors if `xnom`/`xdim` missing or effective X outside bounds.

- **`loosespec`**: Implies `strictspec`. Lenient variant that silently falls
  back to default dimensions when `xnom`/`xdim` is missing, suppresses
  bounds violations, and picks the closest-to-spec gridfit snap when
  neither rounding direction is in-spec. The recommended mode for
  general-purpose output.

`propspec` exists because `strictspec` changes the coordinate system away
from 1pt-per-module, which makes external scaling for bitmap generation
less predictable. `propspec` retains the 1pt base while applying the spec
height ratio — the only spec-aware mode that is fully EPS-safe and
naturally pixel-locked.

All three modes (`strictspec`, `propspec`, `loosespec`) can be set per-symbol
via options or globally via `global_ctx`. Each encoder reads global
defaults via the `global_encoder_defaults` dispatch helper, guarded by
`_specresolved` so that an inner encoder given a resolved spec by its wrapper
does not re-read global defaults. Typical global configurations:

```postscript
/uk.co.terryburton.bwipp.global_ctx << /loosespec true >> def                          % General purpose (vector, EPS)
/uk.co.terryburton.bwipp.global_ctx << /loosespec true /default_gridfit true >> def    % Bitmap output
/uk.co.terryburton.bwipp.global_ctx << /strictspec true >> def                         % Strict validation
```

**Options:** `strictspec` (bool), `propspec` (bool, linear only), `loosespec`
(bool), `mag` (real, default 1.0), `xdim` (mm), `hdim` (mm), `ast`
(string, default `(default)`), `xnom`/`hnom`/`xmin`/`xmax` (mm, sentinel
-1.0). `height` defaults to -1.0 (sentinel); each encoder falls back to its
own default when the sentinel survives. `modunit` (int) is not an option:
each encoder sets it after processing its options.

**Application Specification Tables (ASTs):** `render.ast` is a static readonly
dict mapping encoder names to named spec profiles (GS1 SSTs 1-13, ISO
defaults). Entries may share dicts via `index` to reduce allocation.
`apply_ast` fills -1.0 sentinel values from the selected profile into the
caller's dict using `currentdict`; user-provided values (non-sentinel) are
preserved. When the encoder is in the AST table but the requested profile
is not found, `default` silently passes; non-default profiles error.

**Helpers in render (dispatch table):**

- `global_encoder_defaults` — reads `loosespec`, `strictspec`, `propspec` from
  `global_ctx` when local values are false; guarded by `_specresolved` to
  prevent inner encoders from re-reading. `loosespec` implies `strictspec`.
  In an encoder that declares `utf8`, also reads `default_utf8` when `utf8` is
  false and, under `utf8`, `default_assumeeci` when `assumeeci` is unset;
  guarded by `_inputprocessed`. An encoder that declares `utf8` calls it, even
  a wrapper that takes no spec mode itself.
- `global_renderer_defaults` — reads `default_barcolor`,
  `default_backgroundcolor`, `default_bordercolor`, `default_inkspread`,
  `default_griddpi`, `default_gridfit`, `default_utf8` from `global_ctx`
- `apply_ast` — fills spec sentinels from AST; returns `true` or
  `/errorname (info) false`
- `resolve_strictspec` — validates `mag`/`xdim` exclusivity, resolves `xdim`
  from `xnom * mag`, resolves `hdim` from `hnom * mag` (if defined in
  caller's dict), validates bounds via `validate_xdim`. Under `loosespec`:
  silently disables `strictspec` when `xnom`/`xdim` missing, suppresses
  bounds errors
- `resolve_height` — pure function, returns derived height on the stack
  (or current `height` if not applicable). Under strictspec with `hdim`,
  derives from `hdim/xdim`. Otherwise derives from `hnom/xnom` when
  `hnom != -1 AND (strictspec OR propspec)`. Pixel-locks (rounds) under
  propspec; not under strictspec. Under propspec, `height` acts as a
  multiplier on the derived value (1.0 = identity); under strictspec,
  `height` is not permitted (use `hdim`).
- `zerometrics` — `font size`; selects the font and returns the advance
  width and bounding box of its zero, `wx llx lly urx ury`, which centre
  encoder-positioned text on its ink and give the ascent of aligned text.
  Deriving the outline of a glyph is expensive, so `measurezero` measures
  the current font once, in thousandths of its size and rounded, with the
  CTM cancelled so that the scale and rotation of the symbol do not matter.
  The measurements are kept by the name of the font in the FIFO cache
  `render.zerocache`: a name that comes to denote another font keeps the
  earlier measurements. The font is measured before the cache's `fetch`
  is entered, since a glyph procedure may look up names that `fetch`
  defines, or draw a symbol that measures the same font. A font given as a
  dictionary is measured each time.
- `validate_xdim` — low-level `xdim xmin xmax` bounds check; returns `true`
  or `/errorname (info) false` with formatted error string
- `report` — `key value`; puts the value into a caller-supplied
  `uk.co.terryburton.bwipp.report` dictionary found with `where`, otherwise
  does nothing. Renderers record `xdim`, `ydim` (matrix) or `hdim` (linear),
  `xmin` and `xmax` in mm as they apply the strictspec scale; `gridfit`
  replaces `xdim` with the snapped value and rescales the caller's vertical
  keys, recording the factors as `gridscale`, an array of the X and Y
  factors (the bar height scales with X; the module height and MaxiCode's
  row pitch snap separately), so that dividing by them recovers the
  specification's values. `resolve_strictspec` records `hnom` (`hnom *
  mag`, in mm) where it derives a linear encoder's default `hdim`, so that
  a user `hdim` below it shows truncation; wrappers leave this to the
  encoder that they wrap.
  `resolve_strictspec` (and `renmatrix`, for `width`/`height`) record
  `fallback` and `fallbackmsg`, the name and message of the error that
  loosespec suppressed when it drops out of spec mode.
- `specfail` — `errorname message`; a physical specification that cannot
  apply: raises the error under strictspec, and under loosespec reports it as
  `fallback`/`fallbackmsg` (a copy of the message) for the caller to drop out
  of spec mode
  Encoders record `checkdigit` when they add check characters on the
  user's behalf (a short input or `includecheck`), not for check characters
  that the symbology always carries; a `null` value removes a key, so that
  a wrapper can replace what the encoder it wraps recorded.
  `qrcode` records `samparity`, the Structured Append parity of the message
  that it encodes, so that a caller can derive the parity of a message that
  it splits across symbols.
  Encoders of symbols with a size, error correction level, mask or mode
  record the choice under the option that selects it, as that option's
  value, so that giving the reported values as options reproduces the
  symbol. The PDF417 and MicroPDF417 components of a composite record
  nothing, and `gs1-cc` records `ccversion` and `cccolumns` in their place.

**Encoder integration pattern** (see `ean13.ps.src` for linear,
`qrcode.ps.src` for matrix):

1. Declare spec options with -1.0 sentinels (including `height`,
   `loosespec`, `propspec`, `strictspec`)
2. After processoptions, apply global defaults:
   ```postscript
   {null /apply //processoptions exec} stopped {pop stop} if
   /options exch def
   /global_encoder_defaults //render exec
   ```
3. After input validation, call AST and strictspec resolution:
   ```postscript
   /ENCODER ast /apply_ast //render exec not { //raiseerror exec } if
   /resolve_strictspec //render exec
   ```
4. For linear encoders, resolve height with fallback to encoder default,
   naming it only afterwards so that an error leaves the stack clean:
   ```postscript
   /resolve_height //render exec dup -1 eq { pop <default> } if /height exch def
   ```
5. Pass `strictspec`, `loosespec`, `xdim`, `xmin`, `xmax`, `modunit` in the
   intermediate dict

**Linear encoders** add `propspec`, `hdim`, `hnom` and call `resolve_height`.
**Matrix encoders** declare `propspec` but omit `hdim` and `hnom`; `modunit` is typically 2 (1 for stacked-linear
types such as pdf417, micropdf417, codablockf, code16k, code49), or the
global context's `default_modunit`.

**Renderer scaling:** Each renderer applies `xdim 72 mul 25.4 div modunit div
dup scale` when `strictspec` is true. `renmaximatrix` scales to `xdim` per
module in place of the nominal 0.88mm.

**Inkspread semantics:** `inkspread` is the total reduction in the width of
each dark element, half on each edge, as a fraction of the module, and every
renderer defaults it to 0.15. An inkspread of 0 renders the nominal geometry
of the specification, so spacing that a specification makes part of the
symbol, such as the 0.12mm undercut of MaxiCode's dark hexagons, is built in
rather than expressed as inkspread.

**Inkspread under strictspec:** Renderers adjust inkspread to maintain a fixed
physical amount (mm) rather than a proportional reduction. For `renlinear`,
the adjustment is applied before bar width computation (since bars are
pre-computed into the `bars` array). For `renmatrix` and `renmaximatrix`, it
is applied after the strictspec scale, before module rendering. A fixed amount
can span many modules at a small X-dimension, so geometry whose cost grows
with it, the MaxiCode geometry and gridfit dots, limits it to one module.

**Wrapper framework:** The outermost encoder consumes the AST. All wrappers
that have their own AST entry must:

1. Declare spec options (including `propspec`, `hnom`, `ast`), and, for a
   wrapper that gives `/passspec`, those of the inner encoder (such as `hdim`)
2. Call `apply_ast` under their own encoder name
3. Call `resolve_strictspec`
4. For wrappers with a non-1.0 height default: fall back only when the
   sentinel survives and propspec won't derive, and pass the height in
   `changes`:
   ```postscript
   height -1.0 eq { propspec hnom -1 ne and not { /height <default> def } if } if
   ```
5. Call the inner encoder with `/passspec`, or with `/specresolved` where it
   draws only a part of the symbol

Simple wrappers without their own AST (code32, hibccode128, etc.) need no
spec handling and give neither spec flag: the user's spec options reach the
inner encoder, which reads the global spec defaults, applies its own AST and
validates the spec options. Any `height` they declare should default to -1.0 (sentinel)
so propspec/strictspec can derive via the inner encoder.

**Composite wrappers** call both a linear encoder and gs1-cc: the linear
encoder with `/passspec`, and gs1-cc, whose component the composite places
at the linear encoder's module size, with `/specresolved`.


## Performance

### Ghostscript Observed Behaviour

- Dict reads are ~1.3x faster than stack `index`; writes (`def`) are ~1.25x slower than reads
- Stack manipulation wins by avoiding `def`, not by faster access
- `forall` avoids per-iteration `get` overhead compared to `for` + `get`
- `N index` cost is independent of stack depth
- `getinterval` cost is fixed regardless of size (returns a view, not a copy)


### Optimization Patterns

- Use `//name` immediate lookup for static data (avoids runtime allocation and dictionary lookups); use directly rather than creating local aliases (e.g., `//encoder.fnc1` not `/fnc1 //encoder.fnc1 def`)
- Defer expensive computation to lazy init (first-run cost, cached thereafter)
- When `latevars` needs a helper function, define it in static scope (bind it; see `auspost.rsprod`) and reference via `//encoder.helper exec`

**Hot scan techniques**

- Fuse related per-position outputs into one traversal, testing the shared per-position predicate once (build the mask layers together, testing data-vs-function module membership once per module; see `hanxin`, `qrcode`).
- Score every candidate in one traversal when their modules are the bits of one integer, packing adjacent modules into a word and replacing run lengths with bitwise operations on successive words; tally the result against its bytes and total the candidates at the end (see the mask evaluation of `qrcode`).
- Skip a transform whose result is a known no-op rather than computing it (the identity mask yields an all-zero layer, so evaluate the unmasked symbol directly; see `hanxin`).
- Take several adjacent positions at each step by looking up the string that holds them in a static dictionary, with the entry giving the results for all of them and null for anything rare (the corner codes and the stem corners of the region trace; see `renmatrix`).
- Hoist a traversal whose result is candidate-invariant out of the per-candidate loop (the codeword placement walk visits vacant positions in a mask-independent order, so resolve the position sequence once and share it between masks; see `dotcode`).
- Score a symbol together with a variant that differs at a few known positions by keeping a second set of tallies in the same traversal, adjusted only where the variant differs (the lit-edge variant in mask evaluation; see `dotcode`).

**Conditional Assignment Pattern**

Use an inline condition when performing simple conditional assignments:

```postscript
% Bad: Verbose
condition {
    /a 2 def
} {
    /a 5 def
} ifelse

% Good: Concise
/a condition { 2 } { 5 } ifelse def
```


**"Switch" blocks (common exit)**

Long `ifelse` chains can be replaced with a "common exit" pattern for
maintainability. Nested `ifelse` avoids the `repeat`/`exit` overhead, so prefer it in hot paths.

```postscript
% Nested ifelse (faster, harder to modify)
condition1 {
    /c1
} {
condition2 {
    /c2
} ... {
    /default
} ifelse ... } ifelse

% Common exit (slower, easier to maintain)
1 {  % Common exit
    condition1 { /c1 exit } if
    condition2 { /c2 exit } if
    ...
    /default
} repeat
/result exch def
```

**Loops with conditional exit**

Loops should be commented as such in the first line:

```postscript
{  % loop
    condition { exit } if
    ...
} loop
```

**Sizing working dictionaries**

The `N dict begin` that opens a procedure's working dictionary should declare
the number of names that the procedure can define: option defaults, working
variables and helper procedures, including names defined only on some paths.
A dictionary that fills beyond its declared size is grown on every call, which
is expensive, while an oversized one costs allocation for nothing.

Interpreters may round the table up to a power of two yet still grow it when
its length reaches the declared size. A table that is then exactly or nearly
full makes every lookup of a name that is defined further down the dictionary
stack search most of it. When the count exceeds 7/8 of a power of two of 16 or
more, declare a size past that power of two and give the count in a comment
(see `postnet`).

Update the size whenever a change adds a name. `tests/test_dictsizes` holds
each working dictionary to these rules over the PostScript tests: it reports a
site whose names exceed its declared size, or pass 7/8 of a power of two of 16
or more without a size past it and a comment giving the count, or whose comment
gives fewer names than it holds.


**Reading Global Context**

Read configuration from (optional) global context with a default:

```postscript
/configvalue 42 def  % Default
/uk.co.terryburton.bwipp.global_ctx dup where {
    exch get /configkey 2 copy known {get /configvalue exch def} {pop pop} ifelse
} {pop} ifelse
```


**Module-Level Caching with FIFO caches**

For expensive computations that benefit from caching across invocations (e.g.,
generation of Reed-Solomon polynomial coefficients), use the `fifocache`
resource:

```postscript
/encoder.coeffscachemax   N def    % Override with global_ctx.encoder.coeffscachemax
/encoder.coeffscachelimit M def    % Override with global_ctx.encoder.coeffscachelimit
/uk.co.terryburton.bwipp.global_ctx dup where {
    exch get dup
    /encoder.coeffscachemax   2 copy known {get /encoder.coeffscachemax   exch def} {pop pop} ifelse
    /encoder.coeffscachelimit 2 copy known {get /encoder.coeffscachelimit exch def} {pop pop} ifelse
} {pop} ifelse

/encoder.coeffscache encoder.coeffscachemax encoder.coeffscachelimit //fifocache exec def

/encoder.coeffscachefetch {
    /key exch def
    key
    { //encoder.gencoeffs exec }  % Generator procedure
    { length }                    % Cardinality function; applied to output of generator procedure
    //encoder.coeffscache /fetch get exec
} bind def
```

Cache parameter guidelines:

- `max` limits cache entry count (number of keys); `limit` limits total elements (as measured by cardinality function)
- Set `limit=0` to disable caching
- Set `max` and `limit` high enough to avoid evictions when memory allows

Shape what you cache into the exact form the inner loop consumes, so no per-call
massaging is needed: the Reed-Solomon caches hold generator coefficients
reversed and in the log domain with a sentinel for a zero coefficient,
`readonly`, and a companion lazy-init anti-log table spanning two field periods
resolves log-sums without a modulo, so that each RSEC inner-loop step is a
single `get`, log-add, `get` and `xor`/`put`. See `rsecbinary`, `rsecprime`.


**Persistent chain of segments for per-state DP**

When an optimiser maintains a candidate sequence per state and extends them
per character, the naive `getinterval putinterval` copy-and-extend pattern is
O(n^2) overall. Represent each candidate as a persistent chain of segments —
a linked list of `[parent_node, segment_array]` cons cells where extension
adds a new head node sharing the existing prefix via the parent pointer.
Materialise once at the end by walking head-to-root.

This is the pattern used by the encoding optimiser of `azteccode`, which
includes the `flatten` helper.


**Derive each distinct step of a per-state DP once**

What a per-state optimiser does for a character often depends only upon the
costs of the states relative to the cheapest and upon which states can encode
the character. Few such combinations occur, so make each vector of relative
costs a node holding a step for each class of character. Derive a step when it
is first needed, with the choice made for each state, and otherwise look it up,
so that most characters cost a few lookups. Trace back through the choices from
the cheapest final state. See `pdf417` and `micropdf417`.


**Collapse relaxation passes via precomputed closure**

When a per-state optimiser relaxes candidate costs to a fixed point, precompute
the transitive closure of the transition tables so that a single relaxation pass
per character reaches the fixed point rather than iterating to convergence. See
`azteccode`, whose latch tables are transitively closed.


**Shortest encodation over mode states**

To choose between encodation modes, find the shortest encodation by dynamic
programming over the positions of the data with a cost for each mode, then
trace back the tokens of the cheapest path. See `gridmatrix` and `hanxin`,
which share this structure:

- Tokens: from each position and mode, the characters encodable next and the
  mode that they leave the optimiser in. A group that must end its mode, such
  as a shorter final group of numerals, leads to a mode that can only be
  converted out of.
- Conversions: once per position, before the tokens, relax each mode from the
  others, using a static table of conversion costs closed so that one pass
  suffices (`gridmatrix`). Where conversions mostly cost a terminator plus a
  mode indicator, relax from the cheapest mode to close and the few direct
  switches instead (`hanxin`), trying the candidates in the order of the
  modes converted from so that ties resolve as the full table would.
- Storage: keep the costs for a window of positions one longer than the
  longest token, and record the way back as a byte for each mode and
  position, the distance back times 16 plus the mode, in a string for each
  mode, with the mode converted from plus one in another. Strings for each
  mode stay within the 65535 limit at any symbol capacity.
- Output: trace back into a flat array of mode, start and end triples, and
  write the bits into a preallocated buffer through a scratch string.


**Derive per-candidate ECC via code linearity**

Reed-Solomon codes are linear over their field, so when each candidate message
is the base message plus scaled fixed component vectors (e.g. masking adds a
mask codeword and a ramp), compute the ECC of the base message once, cache the
geometry-dependent component ECCs, and derive each candidate's ECC as a cheap
scaled sum — replacing a full Reed-Solomon pass per candidate. See `dotcode`.


### Anti-patterns

- Creating variables (dictionary entries) in hot loops
- Defining static data in the main procedure (hoist to define time, then use `//name`)
- Computing derived data on every invocation (use `latevars`)


**Array Extension in Loops**

Avoid `/arr [ arr aload pop newelem ] def` within loops. This idiom creates a
new array each iteration by unpacking the old array onto the stack, adding new
elements, then repacking.

```postscript
% Bad: O(n^2) array rebuilding
/result [] def
0 1 n 1 sub {
    /i exch def
    /result [ result aload pop i computeValue ] def
} for

% Good: Pre-allocate and fill
/result n array def
0 1 n 1 sub {
    /i exch def
    result i i computeValue put
} for
```

When array size isn't known in advance, `mark ... counttomark array astore` is
fastest (~2x faster than pre-allocate, ~5x faster than aload rebuild):

```postscript
mark
0 1 n 1 sub { computeValue } for  % Leave values on the stack
counttomark array astore
/result exch def
```

If use of stack is difficult, e.g. due to complex backtracking, then
pre-allocate and, if size is bounded, over-size then trim with `getinterval`.

Also pre-allocate when computing an element can raise an error, since the
`mark` and the elements so far would otherwise be orphaned on the stack (see
`gs1process`, which parses each AI value into a pre-allocated array).

Extension of small arrays with `/arr [ arr aload pop ... ] def` is
acceptable for one-time operations outside loops.

For the per-state case where many candidate sequences are extended in
parallel, see "Persistent chain of segments for per-state DP" above.


**Hot Loop Stack Pattern**

In hot loops, avoid `/idx exch def` which incurs `def` overhead each iteration.
Keep loop index on stack instead:

```postscript
% Bad: Creates dictionary entry each iteration
0 1 k {  % E.g. k from an outer loop
    /idx exch def
    % Stuff using "idx" variable...
    arr k idx sub 1 sub get
} for

% Good: Iterator referenced by "index" and finally consumed by "roll"
0 1 k 1 sub {  % idx on stack
    % Stuff using "N index" to access idx on the stack...
    % Finally, roll moves idx to top where we consume it:
    arr k 3 -1 roll sub 1 sub get
} for
```

The RSEC loops in `qrcode`, `datamatrix`, `pdf417` demonstrate advanced uses of this
pattern, including stack-based access to variables outside of the inner loop.


**Updating a dictionary item**

When applying a function to a dictionary key:

```postscript
% Bad: More lookups; verbose
dic /item dic /item get 1 add put

% Good: Clean; efficient
dic /item 2 copy get 1 add put
```

**Beware built-in operators**

When a procedure is `bind`ed, names that match operators are resolved at bind
time. Using operator names as variables causes unexpected behavior:

```postscript
% count is a built-in operator that returns stack depth
(a) (b) (c) count =   % prints 3

% Problem: "count" as a variable in a bound procedure
/badproc {
    /count 5 def
    /count count 1 add def   % BUG: count resolves to operator
    count
} bind def

badproc =   % prints 0 (stack depth), not 6!
```

Common operators to avoid as variable names: `count`, `length`, `index`.


### Profiling

Simple profiling of the overall runtime for some encoder:

```bash
time gs -q -dNOSAFER -dNOPAUSE -dBATCH -sDEVICE=nullpage -c \
  '(build/monolithic/barcode.ps) run
   100 { 0 0 moveto (DATA) (options) /encoder /uk.co.terryburton.bwipp findresource exec } repeat'
```

Detailed per-phase timing using the resource timer utility:

```bash
gs -q -dNOSAFER -dNOPAUSE -dBATCH -sDEVICE=nullpage \
   -I build/resource/Resource -f contrib/development/resource_timer.ps -c '
   0 0 moveto (DATA) (options) /encoder /uk.co.terryburton.bwipp findresource exec
   resource_timer_report
'
```

The resource timer uses the hooks framework to measure time spent in each phase
of resource execution, with hierarchical grouping of related phases.

Instruction counts, which are repeatable on a loaded machine where times are not:

```bash
CASES=contrib/development/profile_encoders_regular.tsv
contrib/development/profile_encoders.pl measure $CASES                    # Encode and render cost of each case
contrib/development/profile_encoders.pl --only qrcode-url phases $CASES   # Cost of each hooked phase
contrib/development/profile_encoders.pl --against OLD.ps compare $CASES   # Compare with another barcode.ps
```

The cases are inputs of regular size and `--scale` lengthens those that are
generated. `profile_encoders_long.tsv` holds some at eight times the length,
which show a cost that grows faster than the data. A shared resource such as a renderer costs the same for every
symbol, so judge changes to it by the small linear cases: a cost that is lost
in a large symbol can double that of an EAN-13.

`make perf` compares the working tree with the code before the change, which
it builds once beneath `build/perf`, and takes under a minute, so run it before
pushing a change to a hot path. Uncommitted changes to the sources are compared
with `HEAD`, otherwise the commits that the upstream branch lacks are compared
with it, and otherwise the last commit with its parent:

```bash
make -j $(nproc) perf                         # Regular cases and some at eight times the length
make perf PERF_AGAINST=2026-10-26             # Against a given tag or commit
make perf PERF_ARGS="--only '^qrcode'"        # Options of profile_encoders.pl, with any $ doubled
make perf-release                             # Report the change since the last release, without failing
make perf-year                                # Report the change over a year, without failing
```

It fails when a case costs over 25% more and at least 0.1M instructions more,
or when the median case, or the median case of the linear symbols, costs over
5% more. The cases that are marked `SLOWER` can then be broken down with
`phases`, for each build in turn using `--bwipp`, where both builds have hooks.

The `ci-performance` job runs the same targets, comparing each push with the
commit that preceded it, with both builds made and measured on the same
runner. It takes far longer than the other jobs, so it has a workflow of its
own, `.github/workflows/performance.yml`. A slowdown that is the accepted price of a change therefore fails only
the push that makes it. The reports compare with the last release and with the
oldest release of the past year, since slowdowns that are each within the
tolerance accumulate. The targets need Linux perf or valgrind, and GNU date.


### Hooks Framework

Resources may be configured to permit named "hooks" at any point in their code:

The following placed at the beginning of the resource definition will create
two hooks (`before` and `after`):

```postscript
/qrcode [/before /after] //setuphooks exec
```

Hooks accept a single parameter and may appear anywhere in the code (as many
times as required):

```postscript
(matrix.layout) //qrcode.before exec
...
(matrix.layout) //qrcode.after exec
```

The above as examples of existing hooks placed at execution phase boundaries.

Non-trivial work belongs within a phase that is hooked, since the cost of work
outside of every phase is not attributed to its resource and goes unnoticed.
The `phases` report of `profile_encoders.pl` gives such work as `(unhooked)`,
with the last hook that preceded it.

**Configuring hooks procedures:**

By default hooks will do nothing other than pop the parameter.

The above pair of hooks is intended to allow measurement of time spent in each
phase via the definition of suitable procedures within global context.

The global context must be configured with a `hooks` dictionary containing
custom procedures related to the hooks, for example:

```postscript
currentglobal true setglobal
/uk.co.terryburton.bwipp.global_ctx <<
    /hooks <<
        /before {20 string cvs print ( before ) print print ( ) print realtime =}
        /after  {20 string cvs print ( after  ) print print ( ) print realtime =}
    >>
>> def
setglobal
```

Example output:
```text
datamatrix before setup.define 20
datamatrix after  setup.define 21
datamatrix before setup.latevars 22
datamatrix after  setup.latevars 40
...
```

When triggered, a hook procedure receives the resource name that triggered it,
as well as the parameter from the code.

To configure a hook procedure for the named hooks in just a single encoder,
create a hooks entries named like `qrcode.before`.


### Profiling Results

Performance enhancements are welcome, but significant gains are hard won.
Large 2D symbols have different bottlenecks: Han Xin and DotCode are mask
evaluation bound; QR Code divides between input encoding, mask evaluation, data
placement and RSEC; Data Matrix is RSEC bound (mitigated by FIFO caches).
Aztec splits roughly evenly between input encoding and RSEC. PDF417 and
MicroPDF417 are fast enough that no single phase dominates. See encoder
source for attempted optimizations.


## Testing

- `tests/run_tests`              - Top-level test orchestrator to run tests for all build variants
- `tests/<variant>/run`          - Script to run the tests for a single build variant
- `tests/ps_tests/test_utils.ps` - PostScript test utility functions
- `tests/ps_tests/*.ps.test`     - Individual resource tests (run from either `build/resource/Resource` or `build/packaged_resource/Resource`); require that test_utils.ps utility is loaded
- `tests/ps_tests/test.ps`       - PostScript test entrypoint: Loads utility functions then runs all resource tests
- `tests/test_requires`          - Holds each resource's REQUIRES line to the resources that it needs, each before those that need it
- `tests/test_wrappers`          - Holds each wrapper encoder to the rules of "Calling an Inner Encoder", and `tests/ps_tests/wrappers.ps.test` to naming how each wrapper hands on each option of its inner encoder that changes what is encoded
- `tests/test_hooks`             - Holds each encoder to defining and calling its before and after hooks
- `tests/test_text`              - Holds each encoder to declaring a text font, size or offset only where the default is drawn (see "Intermediate Dictionaries")
- `tests/test_structures`        - Holds each encoder to returning in its structure only names that its renderer reads, including those that a wrapper adds to its inner encoder's, and the resolved spec (see "Intermediate Dictionaries")
- `tests/test_input`             - Holds each encoder that declares `utf8`, `assumeeci` or `eci` to reading their defaults from `global_ctx`, handing them to `parseinput` together, and testing them
- `tests/test_dictsizes`        - Holds each working dictionary to the names that it holds over the PostScript tests (see "Sizing working dictionaries")
- `tests/xpost_tests`            - Runs the PostScript tests (`run`) and render regression checks (`render`) against the xpost interpreter, with `build/monolithic/barcode.ps`; run by CI, not by `tests/run_tests`
- `tests/distiller_tests`        - Runs the PostScript tests against Adobe Acrobat Distiller, which is not included (see its `README.md`)

The `test_utils.ps` file contains the following utility functions required for
all resource tests:

- `debugIsEqual` - Compare arrays element-wise (`sbs`, `pixs`, `debugcws` output)
- `isEqual`      - Compare a result of any type, checking that the types match (arrays element-wise, scalars directly)
- `isError`      - Verify specific error is raised
- `isErrorInfo`  - Verify specific error is raised with a specific message
- `fuzzTest`     - Accept success or any `bwipp.*` error, failing on any other error, for fuzzing with arbitrary input
- `expandpixs`   - Expand the `pixs` of a structure that has `rowheights`, repeating each row as many times as its height

To access the intermediate dictionary without rendering, each of the encoders
support the following option, which requires `enabledontdraw` to be set in
global context:

- `dontdraw`      - Return structured dict without rendering

Encoders and renderers may have one or more of the following debug options,
each of which requires `enabledebug` to be set in global context:

- `debugcws`      - Return codeword array
- `debugbits`     - Return bit array
- `debugbitseqs`  - Return the bit stream encoded for each group of versions (QR Code)
- `debugecc`      - Return error correction data
- `debughexagons` - Return hexagon positions (MaxiCode)
- `debugbars`     - Return the bars that the linear renderer draws
- `debugguards`   - Return the bounds of the guard whitespace that the renderer draws
- `debugpaths`    - Return the paths that the matrix renderer traces

### Examples of one off testing and debugging

Run tests for just one of the encoders:

```postscript
gs -q -dNOSAFER -dNOPAUSE -dBATCH -sDEVICE=nullpage -I build/resource/Resource \
        -f tests/ps_tests/test_utils.ps -f tests/ps_tests/qrcode.ps.test
```

Debug an encoder's high-level encoding codeword generation:

```postscript
gs -q -dNOSAFER -dNOPAUSE -dBATCH -sDEVICE=nullpage -I build/resource/Resource \
        -c '10 10 moveto (TEST) (debugcws) /qrcode /uk.co.terryburton.bwipp findresource exec =='
```

Debug an encoder's ECC codeword generation:

```postscript
gs -q -dNOSAFER -dNOPAUSE -dBATCH -sDEVICE=nullpage -I build/resource/Resource \
        -c '10 10 moveto (TEST) (debugecc) /datamatrix /uk.co.terryburton.bwipp findresource exec =='
```


### Test Patterns

Success test - validate 1D barcode graphical structure via `sbs` array:

```postscript
(INPUT) (dontdraw) encoder /sbs get
[1 2 1 1 ...] debugIsEqual
```

Success test - validate 2D barcode graphical structure via `pixs` array:

```postscript
(INPUT) (dontdraw) encoder /pixs get
[
    1 0 1 0 ...    % Aligned to shape of 2D bitmap
    0 1 0 1 ...
] debugIsEqual
```

Success test - validate encoder codeword output:

```postscript
{
    (TESTING) (debugcws) encoder
} [32 61 39 ...] debugIsEqual
```

Error test:

```postscript
{ (INPUT) (dontdraw) encoder } /bwipp.encoderErrorName isError
```

For repetitive tests, use template procedures, for example:

```postscript
/eq_tmpl {
    exch { 0 (dontdraw) encoder /sbs get } dup 3 -1 roll 0 exch put
    exch isEqual
} def

(12345678)  [1 1 1 1 2 ...]  eq_tmpl
(87654321)  [1 2 1 1 1 ...]  eq_tmpl
```

```postscript
/eq_tmpl {
    3 1 roll { 0 0 encoder /pixs get }
    dup 3 -1 roll 1 exch put      % insert options
    dup 3 -1 roll 0 exch put      % insert data
    isEqual
} def

(DATA) (eclevel=M) [...pixs...] eq_tmpl
```

```postscript
%
% Success-only smoke test; not comparing output
%
/ok_tmpl {
    { 0 setanycolor true } dup 3 -1 roll 0 exch put
    true isEqual
} def

(112233) ok_tmpl
```

```postscript
%
% Expecting an error
%
/er_tmpl {
    exch { 0 (dontdraw) encoder } dup 3 -1 roll 0 exch put
    exch isError
} def

(INVALID)  /bwipp.encoderBadData  er_tmpl
```

The test harness checks the operand and dictionary stacks and the VM
allocation mode after each test, but cannot see a leaked graphics state. To
test that an error restores it, set distinct graphics state at two levels and
check which one survives:

```postscript
{
    gsave 1.5 setlinewidth
    gsave 2 setlinewidth
    { 0 0 moveto (DATA) (width=0.001) encoder } stopped pop
    grestore currentlinewidth
    grestore
} 1.5 isEqual
```


### Errors test coverage

Test for errors that are raised by the code should be comprehensive.

However some linter errors cannot be triggered because they are masked by other
checks.

GS1 format checks error that are impossible due to format validation running
before linters:
- `GS1valueTooShortForOffsetGCP` - AIs have min >= 14
- `GS1badDateLength` - AIs have fixed-length date fields
- `GS1badTimeLength` - linter defined but unused
- `GS1badPieceTotalLength` - AIs have fixed even length
- `GS1couponTooShortGCPVLI`, `GS1couponTooShortFormatCode` - AIs have min >= 1
- `GS1badLatitudeLength`, `GS1badLongitudeLength` - AIs have fixed length

Unreachable due to earlier validation:
- `GS1UnknownCSET82Character` - `lintcset82` catches first
- `GS1alphaTooLong` - max length fits primes array
- `GS1requiresNonDigit` - checksum requires non-digits

Implementation limits, raised when the interpreter cannot allocate an array or
string of the size needed, which in Ghostscript no input within the encoders'
own limits reaches:
- `azteccodeInputTooLarge`, `qrcodeInputTooLarge`, `deflateInputTooLarge`
- `codablockfSymbolTooLarge`, `code16kSymbolTooLarge`, `d3aqrSymbolTooLarge`,
  `dotcodeSymbolTooLarge`, `micropdf417PixsTooLarge`, `pdf417PixsTooLarge`


## Documentation

Documentation is hosted in the wiki at
<https://github.com/bwipp/postscriptbarcode/wiki>, and these pages are the
source for the PDF and HTML documentation that is hosted at in GitHub Releases.


### Wikidocs Submodule

The `wikidocs/` directory is a Git submodule that tracks the project's GitHub wiki repository.

The GitHub Actions workflow (`.github/workflows/ci.yml`) builds the
documentation. Upon release (i.e. pushing a tag), the job uploads the build
documentation to GitHub releases as `postscriptbarcode-manual.pdf` and
`postscriptbarcode-manual.html`.

To update the submodule to the latest wiki revision:

```bash
git -C wikidocs pull origin master
git add wikidocs
git commit -m "Bumped wikidocs"
```

### Building Documentation

From the `wikidocs` directory:

```bash
make -f __pandoc/Makefile all
```

Outputs:
- `__pandoc/barcodewriter.pdf` - Complete PDF manual
- `__pandoc/barcodewriter.html` - Self-contained HTML documentation

The build requires Pandoc 3.x (the LaTeX template targets Pandoc 3.x output),
the Haskell runtime and LaTeX.


### Wiki Example Images

Example images in the wiki are generated from formatted code blocks in the
markdown files:

```text
Data:    <barcode data>
Options: <encoder options>
Encoder: <encoder name>
```

Followed by an image reference: `![](images/<name>.svg)`

**Generating individual images:**

```bash
contrib/development/make_image.sh svg qrcode 'Hello World' '' > qrcode.svg
contrib/development/make_image.sh pdf qrcode 'Hello World' '' > qrcode.pdf
```

The script supports `png`, `pnm`, `eps`, `pdf`, and `svg` formats. Wiki images use SVG
for the GitHub wiki and PDF for LaTeX documentation.

**Regenerating all wiki images:**

```bash
wikidocs/__pandoc/regenerate_images.pl
```

Both scripts require `build/monolithic/barcode.ps` (run `make` first).


### Adding a New Symbology

**Source code:**
1. `src/<symbology>.ps.src` - Create the resource file (use existing encoder as template)
2. `src/uk.co.terryburton.bwipp.upr` - Add entry to the resource index
3. `tests/ps_tests/<symbology>.ps.test` - Create test file
4. `tests/ps_tests/test.ps` - Register the test file (tests are not discovered automatically)
5. Verify build: `make build/standalone/<symbology>.ps`

**Wiki content for symbologies** (in `wikidocs/` submodule):
1. `symbologies/<Symbology-Name>.md` - Create the documentation page
2. `symbologies/_Sidebar.md` - Add link in appropriate category section
3. `symbologies/Symbologies-Reference.md` - Add entry with thumbnail image(s)
4. `images/<name>.svg` and `images/<name>.pdf` - Example images (use `scale=1`)
5. Related symbology pages - Add cross-references if applicable
6. Option pages that list the symbologies supporting a feature (e.g. `^FNC@` in `options/Input-Processing.md`) - Add the new symbology if applicable

**Wiki content for options** (in `wikidocs/` submodule):
1. `options/<Option-Name>.md` - Create the documentation page
2. `options/_Sidebar.md` - Add link in appropriate section
3. `options/Options-Reference.md` - Add entry if applicable

**Build system:**
1. `wikidocs/__pandoc/Makefile` - Add to `REF_FILES` in appropriate category

**Release tasks** (maintainer only):
- Update homepage in `postscriptbarcode` `gh-pages` branch
- Update GitHub project tags


## Packaging

### OBS (Open Build Service)

Distribution packages are built on OBS for multiple targets across DEB, RPM,
and Arch-based distributions, using two projects:

| Project                                                                                                                                 | Purpose     | Source     | Version format                      |
|-----------------------------------------------------------------------------------------------------------------------------------------|-------------|------------|-------------------------------------|
| [`home:terryburton:postscriptbarcode`](https://build.opensuse.org/package/show/home:terryburton:postscriptbarcode/libpostscriptbarcode) | **Release** | Pinned tag | `@PARENT_TAG@`                      |
| `home:terryburton:postscriptbarcode:dev`                                                                                                | Dev/nightly | HEAD       | `@PARENT_TAG@.@TAG_OFFSET@~nightly` |

**Packaging files:**

- `debian/`                                             - DEB packaging
- `packaging-examples/rpm-based/postscriptbarcode.spec` - RPM spec file
- `packaging-examples/arch-linux/PKGBUILD`              - Arch packaging

**Triggering builds:**

The release project's services run on commit and can be re-triggered via
`osc service remoterun`. Trigger promptly after tagging, before further
commits land. The dev project builds from HEAD on each trigger.

```bash
# Release
osc service remoterun home:terryburton:postscriptbarcode libpostscriptbarcode
osc results home:terryburton:postscriptbarcode libpostscriptbarcode

# Dev/nightly
osc service remoterun home:terryburton:postscriptbarcode:dev libpostscriptbarcode
osc results home:terryburton:postscriptbarcode:dev libpostscriptbarcode
```

### Package Install Tests

Post-install smoke tests verify that packages work after installation. Shared
test scripts in `packaging-examples/install_tests/` run across all distros.

**Package test scripts:**

- `test_postscript.sh`  - Loads `barcode.ps` in GhostScript and generates a barcode
- `test_clib.sh`        - Compiles and runs C example against installed library
- `test_<binding>.sh`   - Tests binding via installed example

## Release Process

1. Update CHANGES date: `sed -i '1s/XXXX-XX-XX/YYYY-MM-DD/' CHANGES` and commit
2. Review CHANGES; verify wikidocs has corresponding symbology/option pages
3. Update wikidocs submodule if needed: `git -C wikidocs pull origin master`
4. Push commits, wait for CI: `gh run watch`
5. After CI succeeds: `make tag && git push origin YYYY-MM-DD`
6. Verify release: `gh release view YYYY-MM-DD`
7. Trigger OBS release build (promptly, before further commits land):
   `osc service remoterun home:terryburton:postscriptbarcode libpostscriptbarcode`
8. Add next placeholder: `sed -i '1i XXXX-XX-XX\n\n*\n\n' CHANGES` and commit/push


## PostScript Language Reminders

**Stack operations:**
```postscript
(a) (b) (c) 3  1 roll => (c) (a) (b)
(a) (b) (c) 3 -1 roll => (b) (c) (a)
(a) (b) (c) 1 index => (a) (b) (c) (b)
(a) (b) (c) /x 1 index def => x = (c), not (b) due to /x on stack!
```

**`readonly` returns a new reference:**
```postscript
/a [ 1 2 3 ] def   % a is writable
a readonly pop     % achieves nothing; a still writable
/c a readonly def  % c is readonly; a remains writable
```

**String literals are shared across invocations** (arrays/dicts are not):
```postscript
/proc {
    /a (0000) def    % Safer: /a (0000) 4 string copy def
    a 0 (1234) putinterval
} def
proc  % First run: a = "1234"
proc  % Subsequent: a starts as "1234", not "0000"!
```

**Strings and names are interchangeable as dictionary keys** (PLRM 3.3.9):
```postscript
/d << /forward 1 >> def   % name key
d (forward) known => true % string lookup matches; interpreter converts via cvn
```


## Encoding Framework

When implementing or modifying an encoder you work from a symbology
specification. Specs vary widely in how clearly they distinguish encoder
concerns from reader, external-standard, and host-application concerns — and
are often muddled or incomplete on these boundaries. The framework here is the
lens to apply when reading a spec: it makes those boundaries explicit so that
for any feature you encounter, you can tell whether it is the encoder author's
responsibility — and equally importantly, what is *not*.

**The barcode symbol is a carrier for a sequence of bytes plus signalling
information.** The bytes may directly carry the intended message, or an
intermediate format (e.g. ECI-encoded data) that the receiving application
interprets further — for example, to decode the bytes as UTF-8 instead of the
symbology's default character encoding (typically Latin-1). The signalling —
primarily the AIM Symbology Identifier prefix — tells the host what kind of
data the bytes represent. Three interfaces govern how all of this gets into and
out of the symbol, each defined by a different specification.

### Interface 1 — Caller ↔ encoder (Input API)

This interface is software-specific. No barcode symbology standard prescribes
how an encoder should accept symbology features from users. Specs typically
include an informative "user guidance" section, but it focuses on practical
printing concerns (printing technology, error correction level, symbol size
selection) rather than on input syntax. BWIPP's convention is described here;
other libraries make different choices.

A core principle: **BWIPP presents features harmoniously across symbologies.**
Each base encoder absorbs symbology-specific quirks at interface 2 so the
user-facing input syntax stays uniform across all encoders. Examples:

- `^FNC1` in first position always means "GS1 mode" regardless of the target symbology — even in DotCode, whose spec inverts the position-based rule (the encoder normalises this internally; see the worked example under "Implications" below).
- In 7-bit-native symbologies (Code 128, Code 39, etc.), the encoder automatically inserts FNC4 escapes to encode bytes 0x80-0xFF — the user just supplies the byte value (e.g. `^200`) and the encoder manages FNC4 emission and shift/latch handling at interface 2.

Where applicable, `gs1*` wrapper encoders (`gs1qrcode`, `gs1datamatrix`,
`gs1-128`, etc.) accept input in the bracketed-AI form
`(01)12312312312312(10)ABC123` directly, producing the FNC1-prefixed form (with
FNC1 separators inserted only where required by AI element-string lengths) for
the base encoder. This is
a second level of harmonisation: users work in the high-level GS1 syntax
familiar to GS1 application designers, without needing to know the underlying
base-encoder FNC1 conventions. See the `gs1process` section under "User API"
above.

Callers pass:

- **Data characters**: literal bytes to encode.
- **Non-data characters** (AIM term) via escape sequences when `parse` / `parsefnc` is enabled:
  - `^FNC1`–`^FNC4` (function characters), `^ECInnnnnn` (ECI escape), `^NUL`/`^001`-`^255` (literal control bytes).
- **Macros**, where supported — wrap the message in a data-character envelope.

`parseinput` translates escapes into sentinel integers (FNCs as small
negatives; ECIs as values < -1000000). The encoder sees one homogeneous stream
— data bytes interleaved with sentinels.

Options (`eclevel`, `version`, `parse`, etc.) are passed separately as
`key=value` pairs and configure the encoder; they are not data.

#### Function character roles

These are typical roles. Symbologies routinely overload them with non-typical
or even inverted semantics, so always consult the target spec.

- **FNC1**: behaviour is defined by the barcode symbology spec strictly by *position*, without conferring meaning. **First position**: the reader sets a particular symbology-identifier modifier value. **Second position**: the reader sets a different modifier value.
  **Third+ position**: the reader transmits as GS (0x1D). What those positions *mean* (e.g. "GS1 AI formatted data", "AIM-denoted industry formatting", "field separator") is layered on by separate standards — GS1 General Specifications and AIM-denoted formatting standards — which the symbology spec does not reference and does not need to.
- **FNC2**: Structured Append flag (a.k.a. Message Append) — multiple physical symbols carry one logical message, reassembled by the reader into a single read.
- **FNC3**: reader programming flag — present anywhere in the symbol, instructs the reader to enter device configuration mode rather than transmit.
- **FNC4**: extended ASCII for 7-bit-native symbologies — a single FNC4 shifts the next character to lift its value from 0-127 into 128-255; two consecutive FNC4s latch the lift for subsequent characters.

Each FNC may be a **flag character** (an *explicit* signal: not transmitted in
the byte stream, but the reader modifies the symbology identifier modifier so
the host knows the feature was active) or a **formatting character** (an
*implicit* effect: alters which bytes the reader transmits, with no other
notification — e.g. FNC1 in third+ position is transmitted as GS, FNC4 lifts a
byte). The same FNC may be both depending on position and symbology.

Example overloads in DotCode: FNC1-in-first-position semantics are *inverted* —
data starting with two digits is *implicitly* treated as GS1, and an explicit
FNC1 in first position *cancels* that implicit GS1 interpretation. DotCode also
reuses FNC2 to declare ECI in extended channel mode and uses FNC3 for message
segmentation: one physical symbol carries multiple separately-delivered
messages, the inverse of Structured Append. None of these match the typical
roles above.

### Interface 2 — Symbology encoding (codewords / bitstream)

Per the symbology spec, the symbol's codewords / bitstream are a sequence drawn from:

- **Data codewords** carrying the message in the active compaction mode (numeric digits packed as triplets, alphanumeric pairs packed into base-45, byte values, multi-byte glyph indices, etc.).
- **Mode-change codewords**. The mechanism varies by symbology:
  - **State machine** (Code 128, Data Matrix, Aztec, PDF417, MaxiCode, DotCode, Code 93, etc. — the prevalent approach): shift codewords (next character only) and latch codewords (subsequent characters until reset) are interleaved with data; the current mode is implicit, initialised per the symbology default and updated as shifts/latches are encountered.
  - **TLV segments** (QR Code, Micro QR, rMQR, Han Xin Code): each contiguous block of one-mode data is bracketed by an explicit mode indicator + (where applicable) length count, followed (optionally) by a mode terminator.
- **Encodings of non-data signals**, *each symbology- and mode-specific*. The encoded bit pattern for an in-data FNC1 (third+ position) depends on which compaction mode is active *and* whether FNC1-in-first is set.
  Examples: Han Xin uses the numeric extension `1111101000`; QR alphanumeric under FNC1-in-first uses `%` (with literal `%` doubled to `%%`); QR byte under FNC1-in-first uses the GS character (0x1D); Data Matrix and Aztec use dedicated codewords. Never assume an FNC1 in input becomes a particular byte in the symbol — the bit pattern depends on both the symbology and the active mode.
- **Macros / envelope codewords** have **global effect**: a single codeword in the symbol expands at the reader into a multi-byte envelope wrapping the entire decoded message. For example, Data Matrix codeword 236 invokes Macro 05 — at the reader the byte stream sent to the host becomes `[)>` + RS + `05` + GS + [decoded data] + RS + EOT (9 envelope bytes for 1 codeword).
  Codeword 237 (Macro 06) is similar with `06`. The encoder emits one codeword; the reader produces the envelope; the host sees bytes added to both ends of the message that the encoder never explicitly wrote.
- **Padding**, **ECC**, structural fixed patterns; termination via specific codeword values, padding sequences, or (in TLV-style symbologies) a dedicated mode-terminator codeword.

**Modes are a compaction strategy, not semantic signalling.** Whether a byte
run is encoded as numeric, alphanumeric, byte, or kanji is purely about output
size. It says nothing about how those bytes are to be interpreted by the host —
that is interface 3's job (via ECI). When a spec uses language like "Kanji input
characters" or "Chinese characters in Region One", read it as "byte sequences
with values within range X". Opportunistic compaction is legitimate regardless
of intended meaning — e.g. encoding a UTF-8 byte run via QR Kanji mode when its
bytes happen to fall in Shift JIS lead/trailer ranges.

**Caveat — application standards may overstep this principle.** Some
application standards (notably postal symbologies) dictate specific internal
encodation choices, blurring the layer-clean rule that compaction is the
encoder's business alone. This is technically a layering violation by the
application standard, but when implementing an encoder against such a standard
you follow the application standard's prescription regardless.

Non-data characters at this interface (FNC bit patterns, ECI codewords,
structured-append markers) do not pass through to interface 3. The reader
strips or transforms them while reconstructing the byte stream. The host does
not see the internal representation of the message at all.

### Interface 3 — Reader ↔ host ("Transfer protocol")

Each symbology spec includes a transfer protocol section that describes how
its encoded features (data, mode-change codewords, FNC characters, ECI
codewords, etc.) translate into the reader's output, and which symbology
identifier modifier values are valid. Cross-symbology standards layer on top:
ISO/IEC 15424 for the symbology identifier syntax, AIM ECI Specification for
ECI escape format. All of these describe mechanics only — none confers meaning
on the bytes transmitted. The encoder doesn't write transfer-protocol artifacts
directly, but the encoder's symbology-encoding choices fully determine what the
reader will produce, so the encoder must know what the reader will do.

Two channels:

- **Basic Channel** (no ECI in the symbol): the reader transmits the AIM Symbology Identifier prefix followed by decoded data bytes. The host interprets the whole stream using the symbology's default character set (usually ISO/IEC 8859-1; Code 128 / EAN are ASCII; Asian symbologies vary).
- **Extended Channel** (one or more ECI codewords in the symbol): the reader transmits the prefix (with the ECI-modifier set) followed by decoded data bytes interleaved with `\nnnnnn` ECI escapes (literal `\` doubled).

The host receives:

- **AIM Symbology Identifier prefix** `]Xn`. `X` is the symbology code (e.g. `Q` QR, `d` Data Matrix, `h` Han Xin, `c` Code 128); `n` is a symbology-specific modifier signalling features observed during decode (`]Q1` ECI, `]Q3` GS1, `]h2` GS1, `]h4` URI, etc.).
- **A flat byte stream**, with reader-applied transformations:
  - FNC1 in third+ position → GS (0x1D) at the host, regardless of how the symbology encoded it. (Per the symbology spec; the symbology spec confers no meaning on this beyond the positional rule. GS1 GenSpec layers the "element separator" interpretation on top.)
    The reader applies the inverse transformation per the active compaction mode — e.g. in QR alphanumeric under FNC1-in-first, single `%` decodes to GS while doubled `%%` decodes to literal `%`.
  - FNC4 (7-bit symbologies) → next byte lifted to 128-255; FNC4 itself not transmitted.
  - ECI codewords → `\nnnnnn` (Extended Channel only).

**The host has zero knowledge of the internal encodation.** Mode boundaries,
compaction choices, and non-data characters do not survive into the byte stream
the host sees. Strict layering follows: never use the symbol's mode boundaries
to influence host-side character set interpretation. The encoder is free to compact
however the symbology allows; the byte stream that the host receives is what
determines meaning, via ECI or default character set, and only via ECI or
default character set. Multiple ECI codewords within a single symbol designate
code-page changes within one logical message — not a mechanism for delivering
distinct messages.

### Implications when adding or modifying an encoder

1. **Input API**: define or reuse the escape sequence; ensure `parseinput` translation produces the right sentinel value.
2. **Codewords / bitstream**: emit the bit pattern the symbology spec mandates for each non-data character. Choose modes for compaction only — never to signal interpretation.
3. **Transfer protocol**: confirm what the reader will produce. Cross-check ISO/IEC 15424 and the symbology's Annex L equivalent (the symbology identifier modifier table) to ensure that the bit patterns emitted at interface 2 cause the reader to set the right modifier.

A common implementation error is conflating the mode indicator (encoder writes
in-band) with the AIM Symbology Identifier (reader emits to the host). They
are at different layers. For example, Han Xin GS1 mode: the encoder writes
mode indicator `1110 0001` into the symbol; the reader observes that and emits
`]h2` to the host. Two distinct things.

**Harmonise the user-facing input API across symbologies.** End users should
not need to know symbology-specific quirks of how non-data characters are
interpreted at interface 2. The encoder (or wrapper helper) translates a uniform
input convention — e.g. `^FNC1` in first position means "GS1 mode" — into the
symbology-correct bit pattern, even when that requires inverted or
context-dependent logic internally. Example from `dotcode.ps.src`: when the
user provides no FNC1 but the data starts with two digits, the encoder emits an
explicit FNC1 to cancel DotCode's implicit GS1 trigger; when the user provides
FNC1 followed by two digits, the encoder skips the explicit FNC1 because
DotCode's implicit-GS1 from leading digits already activates GS1 mode. The user
always writes `^FNC1<...>` first to mean "GS1 mode" regardless of the target
symbology — exactly as for QR Code, Data Matrix, Aztec, and Han Xin.

