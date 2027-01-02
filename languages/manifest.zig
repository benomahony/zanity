/// A rule left out for one language, with the reason, in the manifest's not_applicable or
/// unsupported list.
pub const RuleOmission = struct {
    rule: []const u8,
    reason: []const u8,
};

pub const Entry = struct {
    name: []const u8,
    extensions: []const []const u8,
    ecosystem: []const u8,
    scanner: bool,
    queries: []const []const u8,
    /// Rules this language can't have, because it lacks the construct or its compiler already
    /// rejects the mistake, as Go has no finally. Each says why, so a reviewer can check the claim.
    not_applicable: []const RuleOmission = &.{},
    /// Rules that apply to this language but that zanity can't check in it yet, as weak-hash in
    /// Java, whose MessageDigest.getInstance("MD5") picks the hash by a string. This is zanity's
    /// backlog for the language; each says what is missing.
    unsupported: []const RuleOmission = &.{},
    /// The grammar's C symbol after `tree_sitter_`, when it differs from the name, as
    /// tree-sitter-c-sharp's `c_sharp` differs from `csharp`.
    symbol: []const u8 = "",
};

/// How a language's imports name the files they read.
pub const ImportStyle = enum {
    /// Imports name packages or modules, not files, so imports form no file graph.
    none,
    /// A path relative to the importing file, as `@import("rules.zig")` or `"./rules"`.
    relative,
    /// Dotted names from a source root, as `billing.ledger`; leading dots climb from the
    /// importing file's directory.
    dotted,
    /// Module paths, as Rust's `crate::billing::Ledger`: from the crate root for `crate`, from the
    /// parent module for each `super`, and from the importing file's own module otherwise.
    crate_path,
};

pub const Tables = struct {
    ecosystem: []const u8,
    /// Calls, made bare, that run code no one can review, such as Python's `compile(source, ...)`.
    forbidden_calls: []const []const u8 = &.{},
    /// Methods that run code on any receiver, such as `obj.eval()`; `re.compile` is not one.
    forbidden_methods: []const []const u8 = &.{},
    forbidden_qualified_calls: []const []const u8 = &.{},
    constant_constructors: []const []const u8 = &.{},
    total_conversions: []const []const u8 = &.{},
    length_calls: []const []const u8 = &.{},
    type_checks: []const []const u8 = &.{},
    null_types: []const []const u8 = &.{},
    /// Types a type test accepts null as, so passing it doesn't rule null out: JavaScript's
    /// `typeof null` is "object".
    null_admitting_types: []const []const u8 = &.{},
    /// Methods whose parameters an interface or protocol fixes, such as Python's `__exit__` or
    /// Go's `ServeHTTP`, so a parameter they don't use can't be removed.
    fixed_signatures: []const []const u8 = &.{},
    test_prefixes: []const []const u8 = &.{},
    /// How many words a test's name needs, besides filler such as "test" or "works", to say
    /// what behaviour it expects. Go names a test after the function and its cases in t.Run, so 1.
    test_name_words: u8 = 2,
    sleeps: []const []const u8 = &.{},
    nondeterministic: []const []const u8 = &.{},
    test_doubles: []const []const u8 = &.{},
    /// Test doubles whose first argument names a whole module to replace, such as `vi.mock("./db")`.
    module_doubles: []const []const u8 = &.{},
    /// How a module path starts when it names the project's own code rather than a package, such
    /// as `./` or a `@/` alias; a module double of anything else replaces a dependency.
    own_module_prefixes: []const []const u8 = &.{},
    /// Methods, on any receiver, that give a test double its behaviour as a function, such as
    /// `mockImplementation` or sinon's `callsFake`.
    double_behaviour_methods: []const []const u8 = &.{},
    /// Methods, on any receiver, that read rows from a database through an ORM, such as Drizzle's
    /// and Prisma's `findMany`.
    storage_read_methods: []const []const u8 = &.{},
    storage_sql_second_calls: []const []const u8 = &.{},
    /// SQL calls taking raw, assembled query text in their second argument.
    raw_sql_second_calls: []const []const u8 = &.{},
    /// Tags for a raw SQL template, such as `sql`; a test that runs a SELECT through one reads the
    /// database directly.
    sql_tags: []const []const u8 = &.{},
    /// Calls that check how a test double was called, such as Mockito's `verify(mock)`.
    verification_calls: []const []const u8 = &.{},
    /// Methods, on any receiver, that check how a test double was called, such as
    /// `assert_called_with` or `toHaveBeenCalledWith`.
    verification_methods: []const []const u8 = &.{},
    /// Calls that change state the whole process shares, such as an environment variable or the
    /// working directory, so a test that makes them changes the tests after it.
    process_state_calls: []const []const u8 = &.{},
    /// Calls that read or change the real file system.
    filesystem_calls: []const []const u8 = &.{},
    fixture_reads: []const []const u8 = &.{},
    fixture_default_read: []const []const u8 = &.{},
    fixture_explicit_read: []const []const u8 = &.{},
    fixture_path_wrapper: []const u8 = "",
    /// Methods, on any receiver, that read or change the real file system, such as `read_text`.
    filesystem_methods: []const []const u8 = &.{},
    /// Names a test's own temporary directory goes by, such as pytest's `tmp_path`; file system
    /// calls on a path that starts with one are isolated.
    temp_roots: []const []const u8 = &.{},
    /// File system calls whose path is their second argument, such as Neovim's
    /// `vim.fn.writefile(lines, path)`; the others take it first.
    filesystem_path_second_calls: []const []const u8 = &.{},
    /// Words in the name of a layer that is the machine's own implementation of a service, such as
    /// Blood's `std.sys.Net.Live`; a test that provides any other layer for a service fakes it.
    real_layer_words: []const []const u8 = &.{},
    /// Functions that call a service their own name doesn't show, as Blood's `std.time.sleep` calls
    /// `Clock`; a method such as `std.sys.Fs.write` names its service itself.
    service_wrappers: []const ServiceWrapper = &.{},
    /// Calls that make a temporary file or directory the test framework doesn't clean up.
    unmanaged_temp_calls: []const []const u8 = &.{},
    /// Calls that read what someone types, so a test that makes them waits for a person.
    stdin_reads: []const []const u8 = &.{},
    /// Calls that make a real network request or connection.
    network_calls: []const []const u8 = &.{},
    http_options_calls: []const []const u8 = &.{},
    /// Typed requests whose second argument is a destination URI.
    http_uri_second_calls: []const []const u8 = &.{},
    http_response_option_calls: []const []const u8 = &.{},
    /// Calls among `network_calls` and `filesystem_calls` that only name a resource, such as Kotlin's
    /// `File`, so a test reaches nothing until it calls one of `opening_methods` on the result.
    unopened_calls: []const []const u8 = &.{},
    /// Methods that reach the resource an `unopened_calls` entry names, such as `readText`.
    opening_methods: []const []const u8 = &.{},
    /// Calls that connect to a real database.
    database_calls: []const []const u8 = &.{},
    /// Database names that live only in memory, so a connection to one is isolated.
    in_memory_databases: []const []const u8 = &.{},
    /// Calls that start a real process.
    process_calls: []const []const u8 = &.{},
    /// Process APIs taking the executable as their only argument or as a fixed path parameter.
    fixture_process_only: []const []const u8 = &.{},
    fixture_process_first: []const []const u8 = &.{},
    fixture_process_second: []const []const u8 = &.{},
    /// Process APIs accepting a single input argv array, with its executable first.
    fixture_process_argv: []const []const u8 = &.{},
    /// Names the language or its standard library requires, such as Zig's `format` for `{f}`
    /// or Go's `String`; many types define them, so they are not duplicate names.
    protocol_names: []const []const u8 = &.{},
    /// Functions a framework finds by name in files of a given name, so nothing refers to them.
    hooks: []const Hook = &.{},
    /// Functions a framework finds by name because of what else their file defines at the top
    /// level, such as a migration's `upgrade` in a file that also defines `revision`.
    file_hooks: []const FileHook = &.{},
    /// Calls whose first argument is an error message, such as `logging.error` or `errors.New`.
    error_calls: []const []const u8 = &.{},
    /// Methods whose first argument is an error message on any receiver, such as Rust's `expect`.
    error_methods: []const []const u8 = &.{},
    /// Text that marks a value formatted into a message, such as `{` in Zig or `%` in Go.
    format_markers: []const []const u8 = &.{},
    /// Hash functions too weak to protect anything, such as MD5 and SHA-1.
    weak_hashes: []const []const u8 = &.{},
    /// Calls that make keys Shor's algorithm breaks, split by what the key does because each use
    /// migrates to a different algorithm. Only calls whose name alone fixes the algorithm belong
    /// here: Node's `generateKeyPairSync` or Java's `KeyPairGenerator.getInstance` also make ML-KEM
    /// and ML-DSA keys, so listing them would flag code that has already migrated.
    /// Elliptic-curve or finite-field Diffie-Hellman, which moves to ML-KEM.
    quantum_key_exchanges: []const []const u8 = &.{},
    /// DSA, ECDSA and EdDSA, which move to ML-DSA.
    quantum_signatures: []const []const u8 = &.{},
    /// RSA and generic elliptic-curve keys, whose call doesn't say whether they encrypt or sign,
    /// so the fix has to name both replacements.
    quantum_dual_use: []const []const u8 = &.{},
    /// Calls that take the algorithm as a string, such as Java's `KeyPairGenerator.getInstance` or
    /// Node's `generateKeyPairSync`, so that names too common to report anywhere, such as `"EC"`,
    /// count when passed to them. Distinctive names such as `"RS256"` report wherever they appear.
    quantum_algorithm_calls: []const []const u8 = &.{},
    /// General-purpose pseudo-random APIs that are documented as unsuitable for security decisions.
    weak_randoms: []const []const u8 = &.{},
    /// Pseudo-random initialisers whose first argument supplies their seed.
    seed_calls: []const []const u8 = &.{},
    /// Regular-expression compilers whose first argument is the pattern.
    regex_calls: []const []const u8 = &.{},
    /// CBC constructors whose IV is respectively their first, second or third argument.
    iv_first_calls: []const []const u8 = &.{},
    iv_second_calls: []const []const u8 = &.{},
    iv_third_calls: []const []const u8 = &.{},
    /// XML parser constructors that accept entity-resolution options.
    xml_entity_calls: []const []const u8 = &.{},
    /// AEAD constructors that accept a nonce as a named option.
    aead_nonce_calls: []const []const u8 = &.{},
    /// Constructors that take the nonce itself as their first argument, such as RustCrypto's
    /// `Nonce::from_slice`, whose own documentation shows it with a literal, so a fixed value there
    /// is a fixed nonce.
    aead_nonce_first_calls: []const []const u8 = &.{},
    /// Encryption APIs whose fifth argument is the nonce.
    aead_nonce_fifth_calls: []const []const u8 = &.{},
    /// Password derivation calls whose second, third or fourth argument is the salt.
    password_salt_second_calls: []const []const u8 = &.{},
    password_salt_third_calls: []const []const u8 = &.{},
    password_salt_fourth_calls: []const []const u8 = &.{},
    /// RSA encryption/decryption APIs that select PKCS#1 v1.5 directly or by transformation text.
    rsa_pkcs1_calls: []const []const u8 = &.{},
    rsa_transformation_calls: []const []const u8 = &.{},
    /// Methods on any receiver that take the RSA padding as an argument, such as .NET's
    /// `rsa.Encrypt(data, RSAEncryptionPadding.Pkcs1)`.
    rsa_padding_methods: []const []const u8 = &.{},
    /// Formatting calls whose format string is their first or second argument.
    format_first_calls: []const []const u8 = &.{},
    format_second_calls: []const []const u8 = &.{},
    /// Redirect APIs whose destination is their first or third argument, and redirect methods
    /// whose receiver type is not available from syntax alone.
    redirect_first_calls: []const []const u8 = &.{},
    redirect_third_calls: []const []const u8 = &.{},
    redirect_first_methods: []const []const u8 = &.{},
    /// XPath evaluators whose expression is their first or second argument, and XPath methods.
    xpath_first_calls: []const []const u8 = &.{},
    xpath_second_calls: []const []const u8 = &.{},
    xpath_first_methods: []const []const u8 = &.{},
    /// LDAP query APIs whose filter is a direct method argument.
    ldap_second_methods: []const []const u8 = &.{},
    ldap_third_methods: []const []const u8 = &.{},
    /// HTTP response APIs whose second method argument is a header value.
    header_second_methods: []const []const u8 = &.{},
    /// HTTP response calls whose third argument is a header value, such as Odin's
    /// `server.set_header(ctx, key, value)`.
    header_third_calls: []const []const u8 = &.{},
    /// Template engines whose caller-supplied source is compiled from a call or method argument.
    template_first_calls: []const []const u8 = &.{},
    template_first_methods: []const []const u8 = &.{},
    template_second_methods: []const []const u8 = &.{},
    /// Expression-language parsers whose first method argument is executable expression text.
    expression_first_methods: []const []const u8 = &.{},
    /// APIs that deliberately treat their first argument as already-safe HTML markup.
    raw_html_first_calls: []const []const u8 = &.{},
    /// APIs that send their second argument as an HTML response, such as Odin's
    /// `server.respond_html(ctx, html)`.
    raw_html_second_calls: []const []const u8 = &.{},
    /// Integer parsers whose optional second argument selects the radix.
    integer_parse_calls: []const []const u8 = &.{},
    integer_auto_radix_third_calls: []const []const u8 = &.{},
    /// Browser APIs that open a new browsing context and can retain a writable opener.
    window_open_calls: []const []const u8 = &.{},
    /// The specific check to write for a yes/no check of a comparison or method, such as
    /// unittest's `assertEqual($1, $2)` for `assertTrue(a == b)`: `$1` and `$2` stand for the two
    /// sides, and `negated` is the check for its `assertFalse` form, empty when there is none.
    specific_checks: []const SpecificCheck = &.{},
    /// APIs formally deprecated or removed by the language or its standard library.
    obsolete_calls: []const []const u8 = &.{},
    /// Allocation APIs whose first or second argument controls the amount reserved.
    allocation_size_first_calls: []const []const u8 = &.{},
    allocation_size_second_calls: []const []const u8 = &.{},
    typed_allocation_size_second_calls: []const []const u8 = &.{},
    /// Calls that can run code named in the data they read, such as `pickle.loads`.
    unsafe_deserializers: []const []const u8 = &.{},
    /// Calls that choose a temporary path without securely creating it, leaving a race for an attacker.
    insecure_temp_calls: []const []const u8 = &.{},
    /// Calls that terminate the whole process from inside application or container code.
    process_exit_calls: []const []const u8 = &.{},
    /// Methods that explicitly invoke an object's finalizer instead of leaving lifetime to the runtime.
    explicit_finalizer_methods: []const []const u8 = &.{},
    /// Calls that hand their first argument to a shell as a command line.
    shell_calls: []const []const u8 = &.{},
    /// Methods, on any receiver, whose first argument is SQL text, such as `execute`.
    sql_methods: []const []const u8 = &.{},
    /// Calls that write their arguments to a log or the console.
    log_calls: []const []const u8 = &.{},
    /// Wall-clock reads, which jump when the clock is adjusted, so they can't time a duration.
    wall_clocks: []const []const u8 = &.{},
    /// Calls that return something to await, which does nothing unless awaited.
    async_calls: []const []const u8 = &.{},
    /// Explicitly discarded call results that are future handles, not asynchronous functions.
    future_calls: []const []const u8 = &.{},
    /// Typed lock acquisition methods for a matched empty critical section.
    lock_acquires: []const []const u8 = &.{},
    /// Tracing calls and methods that start a span the caller must end, such as OpenTelemetry's
    /// `tracer.start_span`, and the methods that end one; a span started in a `with` block or a
    /// closure the library runs ends itself, so its calls are not listed.
    span_start_calls: []const []const u8 = &.{},
    span_start_methods: []const []const u8 = &.{},
    span_end_methods: []const []const u8 = &.{},
    /// Tracing calls and methods whose first argument names the span, scoped or not.
    span_name_first_calls: []const []const u8 = &.{},
    span_name_first_methods: []const []const u8 = &.{},
    /// Tracing methods whose second argument names the span, as Go's `tracer.Start(ctx, name)` does.
    span_name_second_methods: []const []const u8 = &.{},
    /// Whether a span start returns the context and the span together, as Go's `tracer.Start` does,
    /// so a call to one of its methods that doesn't is something else, such as `cmd.Start()`.
    span_start_pairs: bool = false,
    /// Methods that register a request handler for the route their first argument names, passed
    /// last, as Express's `app.get("/orders", handler)` and Go's `mux.HandleFunc` do.
    route_methods: []const []const u8 = &.{},
    /// Whether a route names its path without a leading `/`, as Vapor's `app.get("orders")`
    /// does, so any quoted first argument is a path; elsewhere a path starts with `/`, which
    /// tells a route from a key, such as `cache.get("recent", load)` takes.
    route_paths_unrooted: bool = false,
    /// Decorator methods that register the function below as a request handler, as FastAPI's
    /// `@app.get(...)` and Flask's `@app.route(...)` do.
    route_decorators: []const []const u8 = &.{},
    /// Methods that get a tracer, such as OpenTelemetry's `trace.get_tracer`, so a file calling
    /// one traces even before it starts a span.
    tracer_methods: []const []const u8 = &.{},
    /// Calls and methods that register instrumentation tracing a framework's handlers without
    /// spans of their own, such as `otelhttp.NewHandler` and `FastAPIInstrumentor.instrument_app`.
    instrumentation_calls: []const []const u8 = &.{},
    instrumentation_methods: []const []const u8 = &.{},
    /// Text in a build, deploy or CI file that attaches instrumentation with no code of its own,
    /// such as the OpenTelemetry Java agent or the Operator's inject annotation, as a whole word.
    instrumentation_markers: []const []const u8 = &.{},
    /// Calls that stop the program for a debugger or dump its state for one.
    debug_calls: []const []const u8 = &.{},
    mutating_calls: []const []const u8 = &.{},
    self_receivers: []const []const u8 = &.{},
    factory_functions_share_type_name: bool = false,
    methods_need_receiver: bool = false,
    /// Whether a name's case says it is exported, as Go's capitalised names are.
    exported_by_case: bool = false,
    /// Whether a call to a capitalised name makes a new object, as `Event()` does in Python.
    constructors_capitalised: bool = false,
    /// Forbidden calls that take an attribute's name second, as `getattr(obj, "name")` does: with a
    /// literal name they are an ordinary, reviewable attribute access.
    attribute_calls: []const []const u8 = &.{},
    /// Generic types written as values, as `dict[str, Any]` is in a `cast()`: a type, not a computation.
    generic_types: []const []const u8 = &.{},
    allocating_calls: []const []const u8 = &.{},
    initializer_prefixes: []const []const u8 = &.{},
    /// Calls that add one element to a collection, such as `push` or `append`, which
    /// allocation-in-loop leaves out because growing costs little spread over the elements.
    growth_calls: []const []const u8 = &.{},
    /// Calls that size a collection, such as `reserve` or `Vec::with_capacity`; reserving on an
    /// existing collection in a loop is how growth is meant to be amortised.
    reserve_calls: []const []const u8 = &.{},
    /// Calls that give the same value for the same arguments and change nothing, such as `len` or
    /// `toLowerCase`; one written with its module, such as `re.compile`, matches only in full.
    pure_calls: []const []const u8 = &.{},
    /// How an expression that makes memory other processes can write starts, up to its arguments,
    /// such as `multiprocessing.Array(`.
    shared_memory: []const []const u8 = &.{},
    /// How an expression that views another object's memory rather than copying it starts, such as
    /// `np.frombuffer(`.
    memory_views: []const []const u8 = &.{},
    /// Lowercase words the language reserves that read no variable, such as `and`, `nil` or `await`.
    reserved_words: []const []const u8 = &.{},
    /// How many bytes a field of each type takes and the boundary it is aligned to, for the
    /// structs whose fields the language lays out in the order they are written.
    field_sizes: []const FieldSize = &.{},
    test_file_prefixes: []const []const u8 = &.{},
    test_file_suffixes: []const []const u8 = &.{},
    /// How to write an assertion that explains its failure. `$condition` is the
    /// asserted condition, `$message` its text as a string, `$shown` one
    /// `assertion_value` per value it reads and `$values` those values.
    assertion_form: []const u8 = "",
    /// `assertion_form` for a condition that reads no values.
    assertion_form_bare: []const u8 = "",
    /// How `$shown` presents one value named `$name`.
    assertion_value: []const u8 = "",
    /// Whether `$message` sits in a format string in `assertion_form`, where braces must be doubled.
    assertion_braces_doubled: bool = false,
    /// Whether `$message` sits in a printf-style format string in `assertion_form`, where `%` must be doubled.
    assertion_percent_doubled: bool = false,
    /// The type each kind of literal in `types.literal_kinds` has, such as `string` for text.
    literal_types: LiteralTypes = .{},
    /// Comment markers that turn a linter's, type checker's or analyser's check off, such as a
    /// marker naming the rules to ignore on that line.
    suppression_markers: []const []const u8 = &.{},
    /// What starts a comment that runs to the end of the line; fixes leave TODOs with it.
    line_comment: []const u8 = "",
    /// What starts a comment documenting the whole file, such as Zig's `//!`, which is never about
    /// the line after it.
    module_comment: []const u8 = "",
    /// Where a test says which behaviour it checks, as the start of a sentence naming the test.
    test_doc: []const u8 = "Add a comment above",
    /// An affix that marks names the language's protocol defines, such as Python's `__name__`.
    protocol_affix: []const u8 = "",
    /// Prefix bytes that mark a name private by convention, such as `_` in Python.
    private_prefixes: []const u8 = "",
    /// How an import names the file it reads, for cyclic-import.
    import_style: ImportStyle = .none,
    /// What turns an import's path into a file's, tried in order, such as `.py` and `/__init__.py`.
    import_suffixes: []const []const u8 = &.{},
    /// Endings a relative import may be written with in place of the file's own, tried without
    /// them when the import as written names no file, as TypeScript's `./rules.js` names `rules.ts`.
    import_stripped_endings: []const []const u8 = &.{},
    /// Whether a dotted import may name something inside a file, as Java's
    /// `com.acme.Outer.Inner` names `com/acme/Outer.java`, so the longest leading part of it that
    /// is a file is tried too.
    import_inner_names: bool = false,
    /// Whether a file can offer what it imports to its own importers, as Python's
    /// `from billing.ledger import post_entry` in `billing/__init__.py` or Rust's `pub use`;
    /// Java cannot, so another context reaches a class only through one the context exports.
    import_reexports: bool = true,
    /// Whether a top-level name that is not importable can be named only in its own file, as in
    /// Zig, and not across a package, as in Go.
    file_private: bool = false,
    /// Calls that refer to every declaration of a file by reflection, such as Zig's
    /// `std.testing.refAllDecls(@This())`, so none of its file-private names is dead.
    reflective_calls: []const []const u8 = &.{},
};

/// A comparison operator or method, such as `==` or `contains`, and the specific checks that show
/// both sides when they fail.
/// The bytes a field of `type` takes and the boundary it starts on; a `prefix` entry covers every
/// type written starting with it, as `*` does a Go pointer.
pub const FieldSize = struct { type: []const u8, size: u8, alignment: u8, prefix: bool = false };

/// Functions at the top level of a file named `file` whose names start with `prefix`, such as
/// pytest's `pytest_configure` in `conftest.py`.
pub const Hook = struct { file: []const u8, prefix: []const u8 };

/// Top-level functions called `names`, in a file that also defines every one of `with` at its top
/// level, such as Alembic's `upgrade` and `downgrade` beside `revision` and `down_revision`.
pub const FileHook = struct { names: []const []const u8, with: []const []const u8 };

/// The functions in `calls` each call `service`.
pub const ServiceWrapper = struct { service: []const u8, calls: []const []const u8 };

pub const SpecificCheck = struct { when: []const u8, check: []const u8, negated: []const u8 = "" };

pub const entries: []const Entry = @import("manifest.zon");
pub const tables: []const Tables = @import("tables.zon");

/// The type a literal of each kind has, empty where the language has no single such type.
pub const LiteralTypes = struct {
    /// A string.
    text: []const u8 = "",
    /// A single character.
    letter: []const u8 = "",
    /// A whole number without a suffix choosing its size.
    whole: []const u8 = "",
    /// A number with a fractional part or exponent, without a suffix choosing its precision.
    fraction: []const u8 = "",
    /// `true` or `false`.
    truth: []const u8 = "",
};
