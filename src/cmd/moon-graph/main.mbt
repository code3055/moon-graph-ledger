///|
extern "js" fn read_file(path : String) -> String? =
  #| function(path) { try { return require('node:fs').readFileSync(path, 'utf8'); } catch (_) { return undefined; } }

///|
extern "js" fn write_file(path : String, content : String) -> Bool =
  #| function(path, content) { try { require('node:fs').writeFileSync(path, content, 'utf8'); return true; } catch (_) { return false; } }

///|
extern "js" fn read_markdown_tree(path : String) -> String? =
  #| function(root) {
  #|   const fs = require('node:fs'), p = require('node:path');
  #|   try {
  #|     const absolute = p.resolve(root), files = [];
  #|     function walk(dir) {
  #|       const entries = fs.readdirSync(dir, { withFileTypes: true }).sort((a, b) => a.name < b.name ? -1 : a.name > b.name ? 1 : 0);
  #|       for (const entry of entries) {
  #|         const full = p.join(dir, entry.name);
  #|         if (entry.isDirectory()) walk(full);
  #|         else if (entry.isFile() && /(\.md|\.markdown)$/i.test(entry.name)) {
  #|           files.push({ path: p.relative(absolute, full).split(p.sep).join('/'), content: fs.readFileSync(full, 'utf8') });
  #|         }
  #|       }
  #|     }
  #|     if (!fs.statSync(absolute).isDirectory()) return undefined;
  #|     walk(absolute);
  #|     files.sort((a, b) => a.path < b.path ? -1 : a.path > b.path ? 1 : 0);
  #|     return JSON.stringify(files);
  #|   } catch (_) { return undefined; }
  #| }

///|
extern "js" fn set_exit_code(code : Int) -> Unit =
  #| function(code) { process.exitCode = code; }

///|
fn fail(message : String, code : Int) -> Unit {
  println("error: " + message)
  set_exit_code(code)
}

///|
fn usage() -> String {
  "MoonGraph Ledger — deterministic graph data processing and audit\n\n" +
  "Usage:\n" +
  "  moon-graph commit <snapshot.json> [--store .ledger]\n" +
  "  moon-graph import <input> [--format json|jsonl] --out <snapshot.json>\n" +
  "  moon-graph docs <markdown-directory> --out <snapshot.json>\n" +
  "  moon-graph audit <snapshot.json> [--rules rules.json] [--out report.json]\n" +
  "  moon-graph diff <base.json> <head.json> [--out delta.json]\n" +
  "  moon-graph explain <snapshot.json> <node-id>\n" +
  "  moon-graph impact <snapshot.json> <node-id> [--direction downstream|upstream]\n" +
  "  moon-graph impact-diff <before.json> <after.json> <node-id> [--direction downstream|upstream]\n" +
  "  moon-graph merge <base.json> <left.json> <right.json> [--out <merged.json>]\n" +
  "  moon-graph stats <snapshot.json>\n\n" +
  "  moon-graph rank <snapshot.json>\n" +
  "  moon-graph kcore <snapshot.json>\n" +
  "  moon-graph bridges <snapshot.json>\n" +
  "  moon-graph dot <snapshot.json> [--out graph.dot]\n\n" +
  "Graph JSON has nodes[] and edges[]; edge endpoints must exist.\n" +
  "Audit rules: acyclic, no_isolated_nodes, max_out_degree, required_root."
}

///|
fn option_value(args : Array[String], option : String) -> String? {
  for i = 0; i + 1 < args.length(); i = i + 1 {
    if args[i] == option {
      return Some(args[i + 1])
    }
  }
  None
}

///|
fn load_graph(path : String) -> Result[@graphledger.Graph, String] {
  match read_file(path) {
    None => Err("cannot read graph: " + path)
    Some(text) => @graphledger.parse_snapshot(text)
  }
}

///|
fn emit(text : String, path : String) -> Bool {
  if path == "" {
    println(text)
    true
  } else if write_file(path, text + "\n") {
    println("wrote " + path)
    true
  } else {
    false
  }
}

///|
fn run() -> Unit {
  let runtime_args = @env.args()
  let args : Array[String] = []
  // `moon run` invokes the JavaScript runtime with the compiled module path
  // before user arguments; skip the runtime prefix when present.
  let start = if runtime_args.length() >= 2 { 2 } else { 0 }
  for i = start; i < runtime_args.length(); i = i + 1 {
    args.push(runtime_args[i])
  }
  if args.length() == 0 || args[0] == "--help" || args[0] == "-h" {
    println(usage())
    return
  }
  let command = args[0]
  let positional = match command {
    "import"
    | "ingest"
    | "docs"
    | "audit"
    | "stats"
    | "commit"
    | "rank"
    | "kcore"
    | "bridges"
    | "dot" => 2
    "diff" | "explain" | "impact" => 3
    "impact-diff" => 4
    "merge" => 4
    _ => {
      fail("unknown command: " + command, 2)
      return
    }
  }
  if args.length() < positional {
    fail("missing positional argument", 2)
    return
  }
  for i = 1; i < positional; i = i + 1 {
    if args[i].contains("--") {
      fail("positional arguments must precede options", 2)
      return
    }
  }
  let seen : Map[String, Bool] = Map([])
  let mut i = positional
  while i < args.length() {
    let key = args[i]
    let allowed = match command {
      "import" | "ingest" => key == "--out" || key == "--format"
      "docs" | "diff" | "merge" | "dot" => key == "--out"
      "commit" => key == "--store"
      "audit" => key == "--out" || key == "--rules" || key == "--format"
      "impact" | "impact-diff" => key == "--direction"
      _ => false
    }
    if !allowed || seen.contains(key) || i + 1 >= args.length() {
      fail("unknown, duplicate, or incomplete option: " + key, 2)
      return
    }
    seen[key] = true
    i += 2
  }
  if option_value(args, "--format") is Some(format) {
    let valid = if command == "audit" {
      format == "json" || format == "markdown"
    } else {
      format == "json" || format == "jsonl"
    }
    if !valid {
      fail("unsupported format for " + command, 2)
      return
    }
  }
  if option_value(args, "--out") is Some(output) {
    let inputs = [args[1]]
    if command == "diff" || command == "merge" {
      inputs.push(args[2])
      if command == "merge" {
        inputs.push(args[3])
      }
    }
    if option_value(args, "--rules") is Some(path) {
      inputs.push(path)
    }
    for input in inputs {
      if !distinct_paths(input, output) {
        fail("output must differ from inputs", 2)
        return
      }
    }
  }
  if command == "import" || command == "ingest" {
    if args.length() < 2 {
      fail("import requires a graph JSON path", 2)
      return
    }
    let output = option_value(args, "--out").unwrap_or("")
    match read_file(args[1]) {
      None => fail("cannot read input: " + args[1], 2)
      Some(text) =>
        match
          (if option_value(args, "--format") == Some("jsonl") {
            @graphledger.parse_jsonl(text)
          } else {
            @graphledger.parse_graph(text)
          }) {
          Err(error) => fail(error, 2)
          Ok(graph) =>
            if !emit(
                @graphledger.graph_json(@graphledger.canonical_graph(graph)),
                output,
              ) {
              fail("cannot write output: " + output, 2)
            }
        }
    }
    return
  }
  if command == "docs" {
    if args.length() < 2 {
      fail("docs requires a directory path", 2)
      return
    }
    let output = option_value(args, "--out").unwrap_or("")
    match read_markdown_tree(args[1]) {
      None => fail("cannot read Markdown directory: " + args[1], 2)
      Some(files) =>
        match @graphledger.markdown_graph_json(files) {
          Err(error) => fail(error, 2)
          Ok(graph) =>
            if !emit(
                @graphledger.graph_json(@graphledger.canonical_graph(graph)),
                output,
              ) {
              fail("cannot write output: " + output, 2)
            }
        }
    }
    return
  }
  if command == "audit" ||
    command == "stats" ||
    command == "explain" ||
    command == "rank" ||
    command == "kcore" ||
    command == "bridges" {
    if args.length() < 2 {
      fail(command + " requires a snapshot path", 2)
      return
    }
    let graph = match load_graph(args[1]) {
      Err(error) => {
        fail(error, 2)
        return
      }
      Ok(graph) => graph
    }
    if command == "stats" {
      ignore(
        emit(@graphledger.report_json(@graphledger.graph_stats(graph)), ""),
      )
      return
    }
    if command == "rank" {
      match @graphledger.page_rank(graph, @graphledger.default_rank_options()) {
        Err(error) => fail(error, 2)
        Ok(ranks) => ignore(emit(@graphledger.report_json(ranks), ""))
      }
      return
    }
    if command == "kcore" {
      ignore(emit(@graphledger.report_json(@graphledger.k_core(graph)), ""))
      return
    }
    if command == "bridges" {
      ignore(emit(@graphledger.report_json(@graphledger.bridges(graph)), ""))
      return
    }
    if command == "explain" {
      if args.length() < 3 {
        fail("explain requires a node ID", 2)
        return
      }
      match @graphledger.explain_node(graph, args[2]) {
        Err(error) => fail(error, 1)
        Ok(explanation) =>
          ignore(emit(@graphledger.report_json(explanation), ""))
      }
      return
    }
    let rules = match option_value(args, "--rules") {
      None => @graphledger.default_rules()
      Some(path) =>
        match read_file(path) {
          None => {
            fail("cannot read rules: " + path, 2)
            return
          }
          Some(text) =>
            match @graphledger.parse_rules(text) {
              Err(error) => {
                fail(error, 2)
                return
              }
              Ok(rules) => rules
            }
        }
    }
    let report = @graphledger.audit(graph, rules)
    let rendered = if option_value(args, "--format") == Some("markdown") {
      @graphledger.audit_markdown(report)
    } else {
      @graphledger.report_json(report)
    }
    if !emit(rendered, option_value(args, "--out").unwrap_or("")) {
      fail("cannot write audit report", 2)
      return
    }
    for finding in report.findings {
      if finding.severity == "error" {
        set_exit_code(1)
      }
    }
    return
  }
  if command == "dot" {
    match load_graph(args[1]) {
      Err(error) => fail(error, 2)
      Ok(graph) =>
        if !emit(
            @graphledger.graph_dot(graph),
            option_value(args, "--out").unwrap_or(""),
          ) {
          fail("cannot write DOT", 2)
        }
    }
    return
  }
  if command == "impact" {
    if args.length() < 3 {
      fail("impact requires a snapshot path and node ID", 2)
      return
    }
    let graph = match load_graph(args[1]) {
      Err(error) => {
        fail(error, 2)
        return
      }
      Ok(graph) => graph
    }
    let direction = option_value(args, "--direction").unwrap_or("downstream")
    match @graphledger.impact(graph, args[2], direction) {
      Err(error) => fail(error, 2)
      Ok(report) => ignore(emit(@graphledger.report_json(report), ""))
    }
    return
  }
  if command == "commit" {
    let root = option_value(args, "--store").unwrap_or(".ledger")
    match load_graph(args[1]) {
      Err(e) => fail(e, 2)
      Ok(graph) => {
        let key = @graphledger.fingerprint(graph)
        match
          persist_snapshot(root, key, @graphledger.graph_json(graph) + "\n") {
          Some(path) => println(path)
          None =>
            fail(
              "cannot persist snapshot (I/O failure or fingerprint collision)", 2,
            )
        }
      }
    }
    return
  }
  if command == "diff" {
    if args.length() < 3 {
      fail("diff requires base and head snapshots", 2)
      return
    }
    let base = match load_graph(args[1]) {
      Err(error) => {
        fail(error, 2)
        return
      }
      Ok(graph) => graph
    }
    let head = match load_graph(args[2]) {
      Err(error) => {
        fail(error, 2)
        return
      }
      Ok(graph) => graph
    }
    if !emit(
        @graphledger.report_json(@graphledger.diff(base, head)),
        option_value(args, "--out").unwrap_or(""),
      ) {
      fail("cannot write diff report", 2)
    }
    return
  }
  if command == "impact-diff" {
    let before = match load_graph(args[1]) {
      Err(error) => {
        fail(error, 2)
        return
      }
      Ok(graph) => graph
    }
    let after = match load_graph(args[2]) {
      Err(error) => {
        fail(error, 2)
        return
      }
      Ok(graph) => graph
    }
    let direction = option_value(args, "--direction").unwrap_or("downstream")
    match @graphledger.impact_delta(before, after, args[3], direction) {
      Err(error) => fail(error, 2)
      Ok(report) => ignore(emit(@graphledger.report_json(report), ""))
    }
    return
  }
  if command == "merge" {
    let base = match load_graph(args[1]) {
      Err(e) => {
        fail(e, 2)
        return
      }
      Ok(g) => g
    }
    let left = match load_graph(args[2]) {
      Err(e) => {
        fail(e, 2)
        return
      }
      Ok(g) => g
    }
    let right = match load_graph(args[3]) {
      Err(e) => {
        fail(e, 2)
        return
      }
      Ok(g) => g
    }
    match @graphledger.merge_graphs(base, left, right) {
      @graphledger.Merged(graph) =>
        if !emit(
            @graphledger.graph_json(graph),
            option_value(args, "--out").unwrap_or(""),
          ) {
          fail("cannot write merged graph", 2)
        }
      @graphledger.Conflicted(conflicts) => {
        println(@graphledger.report_json({ "conflicts": conflicts }))
        set_exit_code(1)
      }
    }
    return
  }
  fail("unknown command: " + command + "\n\n" + usage(), 2)
}

///|
fn main {
  run()
}

///|
extern "js" fn distinct_paths(input : String, output : String) -> Bool =
  #| function(input, output) {
  #|   const fs = require('node:fs'), path = require('node:path');
  #|   const canon = p => { const a = path.resolve(p); const r = fs.existsSync(a) ? fs.realpathSync(a) : a; return process.platform === 'win32' ? r.toLowerCase() : r; };
  #|   try {
  #|     if (!output || canon(input) === canon(output)) return false;
  #|     if (fs.existsSync(input) && fs.existsSync(output)) { const a = fs.statSync(input), b = fs.statSync(output); if (a.dev === b.dev && a.ino === b.ino) return false; }
  #|     return true;
  #|   } catch (_) { return false; }
  #| }

///|
// Exclusive publication; verify existing content to detect hash collisions.
extern "js" fn persist_snapshot(
  root : String,
  key : String,
  content : String,
) -> String? =
  #| function(root, key, content) {
  #|   const fs = require('node:fs'), p = require('node:path'), crypto = require('node:crypto');
  #|   let temp;
  #|   try {
  #|     const directory = p.resolve(root, 'snapshots');
  #|     fs.mkdirSync(directory, {recursive:true});
  #|     const destination = p.join(directory, key + '.json');
  #|     if (fs.existsSync(destination)) return fs.readFileSync(destination,'utf8') === content ? destination : undefined;
  #|     temp = p.join(directory, '.tmp-' + crypto.randomUUID());
  #|     const fd = fs.openSync(temp, 'wx');
  #|     try { fs.writeFileSync(fd, content, 'utf8'); fs.fsyncSync(fd); } finally { fs.closeSync(fd); }
  #|     try { fs.linkSync(temp, destination); }
  #|     catch(e) { if(e.code !== 'EEXIST' || fs.readFileSync(destination,'utf8') !== content) throw e; }
  #|     return destination;
  #|   } catch (_) { return undefined; }
  #|   finally { if (temp) { try { fs.unlinkSync(temp); } catch (_) {} } }
  #| }
