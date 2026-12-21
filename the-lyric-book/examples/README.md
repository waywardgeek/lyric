# The Lyric Book — complete examples

Each directory stands alone. Work in a copy. `output.txt` is expected output; `reject.txt` means the compiler should refuse the source at the indicated location. Use the build instructions in the corresponding section, including `--c-source support.c` for C. For the seven-file and file-reading analyzers, build in the directory with `lyric . -o analyze` and run `./analyze` there. Extra examples from the longer edition are included.

* 1.1 Hello, Lyers!: [tour-hello](tour-hello/) — main.ly, output.txt
* 1.2 The lead: [tour-lead](tour-lead/) — main.ly, output.txt
* 1.3 Correcting a row: [tour-row](tour-row/) — main.ly, output.txt
* 1.4 A borrow isn't a recipe: [tour-stale](tour-stale/) — main.ly, reject.txt
* 1.4 A borrow isn't a recipe: [tour-again](tour-again/) — main.ly, output.txt
* 1.5 Who owns a player?: [tour-shirt](tour-shirt/) — main.ly, output.txt
* 1.6 Whose turn is it?: [tour-radio](tour-radio/) — main.ly, output.txt
* 2.1 The adding machine: [calc-add](calc-add/) — main.ly, output.txt
* 2.3 A tape we can read twice: [calc-desk](calc-desk/) — scan.ly, reader.ly, main.ly, output.txt
* 3.1 One turn of the clock: [clock-turn](clock-turn/) — main.ly, output.txt
* 3.2 Where the width comes from: [clock-late](clock-late/) — main.ly, reject.txt
* 3.2 Where the width comes from: [clock-wide](clock-wide/) — main.ly, output.txt
* 3.2 Where the width comes from: [clock-mixed](clock-mixed/) — main.ly, reject.txt
* 3.2 Where the width comes from: [clock-offset](clock-offset/) — main.ly, output.txt
* 3.3 Constants, checks and deliberate overflow: [clock-constant](clock-constant/) — main.ly, reject.txt
* 3.3 Constants, checks and deliberate overflow: [clock-bits](clock-bits/) — main.ly, output.txt
* 3.4 Shifts, masks and division: [clock-wire](clock-wire/) — main.ly, output.txt
* 3.4 Shifts, masks and division: [clock-round](clock-round/) — main.ly, output.txt
* 3.5 Grouping and evaluation order: [clock-order](clock-order/) — main.ly, output.txt
* 3.6 The clock that lost a second: [clock-precision](clock-precision/) — main.ly, output.txt
* 3.7 A broken alarm: [clock-alarm](clock-alarm/) — main.ly, output.txt
* 4.1 Argument order: [digit-order](digit-order/) — main.ly, output.txt
* 4.2 Values and slots: [digit-take](digit-take/) — main.ly, output.txt
* 4.2 Values and slots: [digit-view](digit-view/) — main.ly, output.txt
* 4.3 Defaults and inference: [digit-weight](digit-weight/) — main.ly, output.txt
* 4.3 Defaults and inference: [digit-hidden](digit-hidden/) — main.ly, reject.txt
* 4.3 Defaults and inference: [digit-fresh](digit-fresh/) — main.ly, output.txt
* 4.3 Defaults and inference: [digit-pick](digit-pick/) — main.ly, output.txt
* 4.3 Defaults and inference: [digit-unknown](digit-unknown/) — main.ly, reject.txt
* 4.4 The first digit of zero: [digit-missing](digit-missing/) — main.ly, reject.txt
* 4.4 The first digit of zero: [digit-leading](digit-leading/) — main.ly, output.txt
* 4.5 A loop with the test in the middle: [digit-wire](digit-wire/) — main.ly, output.txt
* 4.6 Who gets control after `yield`?: [digit-search](digit-search/) — main.ly, output.txt
* 4.7 Recursion and the other end of the number: [digit-dots](digit-dots/) — main.ly, output.txt
* 5.1 Reading backwards: [tape-lines](tape-lines/) — main.ly, output.txt
* 5.2 Length and capacity: [tape-space](tape-space/) — main.ly, output.txt
* 5.3 Bytes and text: [tape-text](tape-text/) — main.ly, output.txt
* 5.3 Bytes and text: [tape-encoding](tape-encoding/) — main.ly, output.txt
* 5.4 A value, a slot and a copy: [tape-stamp](tape-stamp/) — main.ly, output.txt
* 5.4 A value, a slot and a copy: [tape-slot](tape-slot/) — main.ly, output.txt
* 5.4 A value, a slot and a copy: [tape-place](tape-place/) — main.ly, reject.txt
* 5.5 Rows, columns and the price of a visit: [tape-rows](tape-rows/) — main.ly, output.txt
* 5.5 Rows, columns and the price of a visit: [tape-census](tape-census/) — main.ly, output.txt
* 5.6 The batch is still there: [tape-stale](tape-stale/) — main.ly, reject.txt
* 5.6 The batch is still there: [tape-again](tape-again/) — main.ly, output.txt
* 5.6 The batch is still there: [tape-later](tape-later/) — main.ly, reject.txt
* 5.7 Taking the buffer along: [tape-transfer](tape-transfer/) — main.ly, output.txt
* 5.7 Taking the buffer along: [tape-batch](tape-batch/) — main.ly, output.txt
* 6.1 Where a token ends: [ink-span](ink-span/) — main.ly, output.txt
* 6.2 Constructing a struct: [ink-cursor](ink-cursor/) — main.ly, output.txt
* 6.2 Constructing a struct: [ink-order](ink-order/) — main.ly, output.txt
* 6.3 All the fields, or one of the alternatives?: [ink-token](ink-token/) — main.ly, output.txt
* 6.4 When the type is enough: [ink-union](ink-union/) — main.ly, output.txt
* 6.4 When the type is enough: [ink-unique](ink-unique/) — main.ly, output.txt
* 6.4 When the type is enough: [ink-ambiguous](ink-ambiguous/) — main.ly, reject.txt
* 6.5 Bindings, guards and coverage: [ink-cell](ink-cell/) — main.ly, output.txt
* 6.5 Bindings, guards and coverage: [ink-gap](ink-gap/) — main.ly, reject.txt
* 6.6 One guard, two chances?: [ink-pair](ink-pair/) — main.ly, output.txt
* 6.7 What did the pattern bind?: [ink-copy](ink-copy/) — main.ly, output.txt
* 6.8 Nullable handles: [ink-printer](ink-printer/) — main.ly, output.txt
* 7.1 When absence is an error: [key-divide](key-divide/) — main.ly, output.txt
* 7.2 The two exits from `?`: [key-series](key-series/) — main.ly, output.txt
* 7.3 Cleanup before returning: [key-busy](key-busy/) — main.ly, output.txt
* 7.4 Recover here or pass it on?: [key-file](key-file/) — main.ly, output.txt
* 7.5 Who has to look?: [key-ignored](key-ignored/) — main.ly, reject.txt
* 7.5 Who has to look?: [key-boundary](key-boundary/) — main.ly, reject.txt
* 7.6 When failure is a bug: [key-impossible](key-impossible/) — main.ly, reject.txt
* 7.6 When failure is a bug: [key-bench](key-bench/) — main.ly, output.txt
* 8.1 Identity and membership: [league-transfer](league-transfer/) — main.ly, output.txt
* 8.1 Identity and membership: [league-shortcut](league-shortcut/) — main.ly, reject.txt
* 8.3 A registration has two owners: [league-shirts](league-shirts/) — main.ly, output.txt
* 8.4 A scout has no such authority: [league-scout](league-scout/) — main.ly, output.txt
* 8.4 A scout has no such authority: [league-retire](league-retire/) — main.ly, output.txt
* 9.1 What a saved handle buys: [lifetime-rivals](lifetime-rivals/) — main.ly, reject.txt
* 9.2 Reacquire or preserve?: [lifetime-survivors](lifetime-survivors/) — main.ly, output.txt
* 9.3 A live object can lose its storage: [lifetime-row](lifetime-row/) — main.ly, reject.txt
* 9.3 A live object can lose its storage: [lifetime-rematch](lifetime-rematch/) — main.ly, output.txt
* 9.4 Who uses the registration next?: [lifetime-visit](lifetime-visit/) — main.ly, reject.txt
* 9.4 Who uses the registration next?: [lifetime-drain](lifetime-drain/) — main.ly, output.txt
* 9.6 When any holder will do: [lifetime-proof](lifetime-proof/) — main.ly, output.txt
* 9.7 Closing a shared file: [lifetime-file](lifetime-file/) — main.ly, output.txt
* 10.1 Look backwards: [booking-pairs](booking-pairs/) — main.ly, output.txt
* 10.2 From a spelling to a player: [booking-index](booking-index/) — main.ly, output.txt
* 10.3 Which order?: [booking-order](booking-order/) — main.ly, output.txt
* 10.4 The first booking belongs on the player: [booking-audit](booking-audit/) — main.ly, output.txt
* 11.3 The analyzer: [circuit-path](circuit-path/) — main.ly, output.txt
* 12.2 A program in seven files: [split-circuit](split-circuit/) — main.ly, run.ly, common/model.ly, reader/rows.ly, wiring/pins.ly, timing/scan.ly, reporting/path.ly, output.txt
* 12.4 Loading a file and seeing its names: [hidden-scale](hidden-scale/) — main.ly, display/print.ly, units/scale.ly, reject.txt
* 13.1 Search for a gap: [first-tick](first-tick/) — main.ly, output.txt
* 13.3 An operation we never called: [missing-equality](missing-equality/) — main.ly, reject.txt
* 13.4 Asking for less: [replay-window](replay-window/) — main.ly, output.txt
* 13.6 Selecting code by type: [trace-preview](trace-preview/) — main.ly, output.txt
* 13.8 Writing a relationship: [press-slot](press-slot/) — main.ly, output.txt, slot.ly
* 14.1 Copying a file: [binary-copy](binary-copy/) — main.ly, output.txt
* 14.3 The most frequent line: [frequent-line](frequent-line/) — main.ly, output.txt
* 14.5 Permanent names and temporary counts: [retry-rate](retry-rate/) — main.ly, output.txt
* 14.6 Give the analyzer a file: [file-circuit](file-circuit/) — circuit.txt, run.ly, input.ly, output.txt, main.ly, common/model.ly, reader/rows.ly, wiring/pins.ly, timing/scan.ly, reporting/path.ly
* 15.1 A call in two installments: [print-job](print-job/) — main.ly, output.txt
* 15.2 What did the sender promise?: [three-offers](three-offers/) — main.ly, output.txt
* 15.3 A pipeline for broken lines: [number-lines](number-lines/) — main.ly, output.txt
* 15.4 Closing down: [lost-offer](lost-offer/) — main.ly, output.txt
* 15.5 What survives a pause?: [paused-row](paused-row/) — main.ly, reject.txt
* 15.5 What survives a pause?: [fresh-row](fresh-row/) — main.ly, output.txt
* 15.6 A promise not to suspend: [slow-argument](slow-argument/) — main.ly, reject.txt
* 16.1 Two arguments become three: [has-byte](has-byte/) — main.ly, support.c, output.txt
* 16.3 Writing the caller's bytes: [line-ends](line-ends/) — main.ly, support.c, output.txt
* 16.4 When does the loan start?: [late-growth](late-growth/) — main.ly, support.c, reject.txt
* 17.1 A wide circuit: [wide-gates](wide-gates/) — bank.ly, output.txt
* A.1 Lines and delimiters: [line-breaks](line-breaks/) — main.ly, output.txt
* A.2 Names and literals: [escape-width](escape-width/) — main.ly, output.txt
* B.1 Ranges and literals: [byte-limit](byte-limit/) — main.ly, reject.txt
* B.2 Initialization: [blank-stock](blank-stock/) — main.ly, output.txt
* B.4 Choosing an integer type: [sum-width](sum-width/) — main.ly, output.txt
* B.4 Choosing an integer type: [two-extensions](two-extensions/) — main.ly, output.txt
* B.5 Integer edge cases: [negative-pages](negative-pages/) — main.ly, output.txt
* B.6 Floating point and casts: [zero-sign](zero-sign/) — main.ly, output.txt
* B.7 Display and format fields: [report-width](report-width/) — main.ly, output.txt
* C.2 Assignment, replacement and return: [file-page](file-page/) — main.ly, output.txt
* C.2 Assignment, replacement and return: [spent-page](spent-page/) — main.ly, reject.txt
* C.2 Assignment, replacement and return: [late-page](late-page/) — main.ly, output.txt
* C.3 Passing arguments: [three-readings](three-readings/) — main.ly, output.txt
* D.2 Files and descriptors — std.io: [stamp-close](stamp-close/) — main.ly, output.txt
* E.2 Native code and libraries: [link-version](link-version/) — main.ly, support.c, output.txt
* F.2 Exercise 3.2 — The missing sixty-fifth bit: [mean-readings](mean-readings/) — main.ly, output.txt
* F.3 Exercise 5.3 — Moving the holes to the end: [move-rows](move-rows/) — main.ly, output.txt
* F.4 Exercise 9.2 — Cancelling even shirts: [even-shirts](even-shirts/) — main.ly, output.txt
